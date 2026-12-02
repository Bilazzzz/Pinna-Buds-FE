"""Check the packaged iOS app and its widget before publishing the IPA."""

import argparse
from pathlib import Path, PurePosixPath
import plistlib
import posixpath
import re
import stat
import subprocess
import tempfile
import zipfile


APP_ID = "io.github.zasaonsk.pinna"
APP = PurePosixPath("Payload/Pinna.app")
WIDGET = APP / "PlugIns/PinnaWidgets.appex"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def run(*args):
    return subprocess.check_output(args, text=True, stderr=subprocess.STDOUT)


def dependency_available(dependency, bundle, entries):
    if dependency.startswith(("/System/Library/", "/usr/lib/")):
        return True
    prefix, _, name = dependency.partition("/")
    if prefix in {"@loader_path", "@executable_path"}:
        return posixpath.normpath((bundle / name).as_posix()) in entries
    if prefix == "@rpath":
        if any((root / "Frameworks" / name).as_posix() in entries for root in (bundle, APP)):
            return True
        if name.startswith("libswift") and name.endswith(".dylib"):
            sdk = Path(run("xcrun", "--sdk", "iphoneos", "--show-sdk-path").strip())
            return (sdk / "usr/lib/swift" / name).with_suffix(".tbd").is_file()
    return False


def verify_binary(archive, bundle, executable, frameworks, directory, entries):
    path = (bundle / executable).as_posix()
    member = archive.getinfo(path)
    require(member.external_attr >> 16 & stat.S_IXUSR, f"Missing execute permission: {path}")
    binary = archive.extract(member, directory)
    run("xcrun", "lipo", binary, "-verify_arch", "arm64")
    platform = run("xcrun", "vtool", "-arch", "arm64", "-show-build", binary)
    require(re.search(r"^\s*platform\s+(?:IOS|2)\s*$", platform, re.MULTILINE), f"Expected iOS device binary: {path}")
    header = run("xcrun", "otool", "-arch", "arm64", "-hv", binary)
    require(re.search(r"\b(?:MH_)?EXECUTE\b", header), f"Expected Mach-O executable: {path}")
    report = run("xcrun", "otool", "-arch", "arm64", "-L", binary)
    dependencies = [line.strip().split(" (", 1)[0] for line in report.splitlines()[1:] if line.strip()]
    for framework in frameworks:
        require(any(f"/{framework}.framework/" in name for name in dependencies), f"Missing {framework} linkage: {path}")
    for dependency in dependencies:
        require(dependency_available(dependency, bundle, entries), f"Unresolved dependency in {path}: {dependency}")

    # ldid carries the App Group for SideStore to re-sign, without any developer identity.
    entitlements = plistlib.loads(run("ldid", "-e", binary).encode())
    groups = entitlements.get("com.apple.security.application-groups")
    require(groups == [f"group.{APP_ID}"], f"Unexpected App Group entitlements: {path}")
    for key in ("application-identifier", "com.apple.developer.team-identifier"):
        require(key not in entitlements, f"Developer identity in sideload package: {path}")
    print(f"{path} (iOS arm64)\n" + "\n".join(f"  {name}" for name in dependencies))


def verify(ipa, version, build):
    with zipfile.ZipFile(ipa) as archive, tempfile.TemporaryDirectory() as directory:
        names = archive.namelist()
        entries = set(names)
        require(len(entries) == len(names), "Duplicate paths in IPA")
        damaged = archive.testzip()
        require(damaged is None, f"Damaged ZIP member: {damaged}")
        for name in names:
            require(name == "Payload/" or name.startswith(f"{APP}/"), f"Unexpected IPA path: {name}")
            require(".." not in PurePosixPath(name).parts, f"Invalid IPA path: {name}")
            require(not name.endswith("/embedded.mobileprovision"), f"Unexpected provisioning profile: {name}")

        for bundle, executable, identifier, package_type, frameworks in (
            (APP, "Pinna", APP_ID, "APPL", ("CoreBluetooth", "SwiftUI")),
            (WIDGET, "PinnaWidgets", f"{APP_ID}.widgets", "XPC!", ("WidgetKit", "SwiftUI")),
        ):
            require(str(bundle / "ru.lproj/Localizable.strings") in entries, f"Missing Russian localisation: {bundle}")
            info = plistlib.loads(archive.read(str(bundle / "Info.plist")))
            expected = {
                "CFBundleExecutable": executable,
                "CFBundleIdentifier": identifier,
                "CFBundlePackageType": package_type,
                "CFBundleSupportedPlatforms": ["iPhoneOS"],
                "CFBundleShortVersionString": version,
                "CFBundleVersion": build,
                "MinimumOSVersion": "16.0",
            }
            for key, value in expected.items():
                require(info.get(key) == value, f"{bundle} {key} must be {value!r}; got {info.get(key)!r}")
            if bundle == APP:
                require(str(bundle / "ru.lproj/InfoPlist.strings") in entries, "Missing Russian permission strings")
                usage = info.get("NSBluetoothAlwaysUsageDescription")
                require(isinstance(usage, str) and usage.strip(), "Missing NSBluetoothAlwaysUsageDescription")
                require("bluetooth-central" in info.get("UIBackgroundModes", []), "Missing bluetooth-central background mode")
                require(info.get("CFBundleDisplayName") == "Pinna", "Unexpected app name")
            else:
                extension = info.get("NSExtension", {}).get("NSExtensionPointIdentifier")
                require(extension == "com.apple.widgetkit-extension", "Missing WidgetKit extension point")
            verify_binary(archive, bundle, executable, frameworks, directory, entries)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("version")
    parser.add_argument("build")
    args = parser.parse_args()
    try:
        verify(args.ipa, args.version, args.build)
    except subprocess.CalledProcessError as error:
        parser.exit(1, f"{error}\n{error.output}")
    except (KeyError, ValueError, zipfile.BadZipFile) as error:
        parser.exit(1, f"IPA verification failed: {error}\n")
