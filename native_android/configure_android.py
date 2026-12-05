import os
import re
import glob
import xml.etree.ElementTree as ET


def find_main_activity():
    matches = glob.glob("android/app/src/main/kotlin/**/MainActivity.kt", recursive=True)
    if matches:
        return matches[0]
    java_matches = glob.glob("android/app/src/main/java/**/MainActivity.java", recursive=True)
    if java_matches:
        target = java_matches[0].replace("/java/", "/kotlin/").replace(".java", ".kt")
        os.makedirs(os.path.dirname(target), exist_ok=True)
        os.remove(java_matches[0])
        return target
    fallback = "android/app/src/main/kotlin/com/downloader/video_downloader/MainActivity.kt"
    os.makedirs(os.path.dirname(fallback), exist_ok=True)
    return fallback


def copy_main_activity():
    target_path = find_main_activity()
    package_name = "com.downloader.video_downloader"
    if os.path.exists(target_path):
        with open(target_path, "r", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line.startswith("package "):
                    package_name = line.replace("package ", "").strip()
                    break

    with open("native_android/MainActivity.kt", "r", encoding="utf-8") as f:
        kotlin_src = f.read()

    kotlin_src = re.sub(
        r"^package\s+[^\r\n]+",
        f"package {package_name}",
        kotlin_src,
        count=1,
        flags=re.MULTILINE,
    )
    with open(target_path, "w", encoding="utf-8") as f:
        f.write(kotlin_src)
    print(f"Copied MainActivity.kt to {target_path} (package: {package_name})")


def configure_manifest():
    manifest_path = "android/app/src/main/AndroidManifest.xml"
    ANDROID_NS = "http://schemas.android.com/apk/res/android"
    ET.register_namespace("android", ANDROID_NS)

    tree = ET.parse(manifest_path)
    root = tree.getroot()

    existing_perms = set()
    for elem in root.findall("uses-permission"):
        name = elem.get(f"{{{ANDROID_NS}}}name")
        if name:
            existing_perms.add(name)

    required_perms = [
        ("android.permission.INTERNET", None),
        ("android.permission.ACCESS_NETWORK_STATE", None),
        ("android.permission.READ_EXTERNAL_STORAGE", "32"),
        ("android.permission.WRITE_EXTERNAL_STORAGE", "29"),
    ]

    for perm_name, max_sdk in required_perms:
        if perm_name not in existing_perms:
            perm_elem = ET.Element("uses-permission")
            perm_elem.set(f"{{{ANDROID_NS}}}name", perm_name)
            if max_sdk:
                perm_elem.set(f"{{{ANDROID_NS}}}maxSdkVersion", max_sdk)
            root.insert(0, perm_elem)

    app_elem = root.find("application")
    if app_elem is not None:
        app_elem.set(f"{{{ANDROID_NS}}}extractNativeLibs", "true")
        app_elem.set(f"{{{ANDROID_NS}}}usesCleartextTraffic", "true")
        app_elem.set(f"{{{ANDROID_NS}}}requestLegacyExternalStorage", "true")

    tree.write(manifest_path, encoding="utf-8", xml_declaration=True)
    print("Configured AndroidManifest.xml successfully.")


def configure_proguard():
    proguard_path = "android/app/proguard-rules.pro"
    rules = (
        "\n# Keep youtubedl-android and Jackson models in release builds\n"
        "-keep class com.yausername.** { *; }\n"
        "-dontwarn com.yausername.**\n"
        "-keep class com.fasterxml.jackson.** { *; }\n"
        "-dontwarn com.fasterxml.jackson.**\n"
    )
    existing = ""
    if os.path.exists(proguard_path):
        with open(proguard_path, "r", encoding="utf-8") as f:
            existing = f.read()
    if "com.yausername" not in existing:
        with open(proguard_path, "w", encoding="utf-8") as f:
            f.write(existing + rules)
    print("Configured proguard-rules.pro successfully.")


def configure_gradle():
    kts_path = "android/app/build.gradle.kts"
    groovy_path = "android/app/build.gradle"

    if os.path.exists(kts_path):
        with open(kts_path, "r", encoding="utf-8") as f:
            content = f.read()

        content = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 24", content)
        content = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", "minSdk = 24", content)

        if "abiFilters" not in content:
            content = content.replace(
                "minSdk = 24",
                'minSdk = 24\n        ndk { abiFilters += listOf("armeabi-v7a", "arm64-v8a", "x86_64") }',
                1,
            )

        if "useLegacyPackaging" not in content:
            content = content.replace(
                "android {",
                "android {\n    packaging { jniLibs { useLegacyPackaging = true } }",
                1,
            )

        if "youtubedl-android" not in content:
            content += (
                "\n\ndependencies {\n"
                '    implementation("io.github.junkfood02.youtubedl-android:library:0.17.2")\n'
                '    implementation("io.github.junkfood02.youtubedl-android:ffmpeg:0.17.2")\n'
                '    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.7.3")\n'
                "}\n"
            )
        with open(kts_path, "w", encoding="utf-8") as f:
            f.write(content)
        print("Configured android/app/build.gradle.kts successfully.")

    elif os.path.exists(groovy_path):
        with open(groovy_path, "r", encoding="utf-8") as f:
            content = f.read()

        content = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 24", content)
        content = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 24", content)

        if "abiFilters" not in content:
            if "minSdk = 24" in content:
                content = content.replace(
                    "minSdk = 24",
                    'minSdk = 24\n        ndk { abiFilters "armeabi-v7a", "arm64-v8a", "x86_64" }',
                    1,
                )
            elif "minSdkVersion 24" in content:
                content = content.replace(
                    "minSdkVersion 24",
                    'minSdkVersion 24\n        ndk { abiFilters "armeabi-v7a", "arm64-v8a", "x86_64" }',
                    1,
                )

        if "useLegacyPackaging" not in content:
            content = content.replace(
                "android {",
                "android {\n    packagingOptions { jniLibs { useLegacyPackaging true } }",
                1,
            )

        if "youtubedl-android" not in content:
            content += (
                "\n\ndependencies {\n"
                "    implementation 'io.github.junkfood02.youtubedl-android:library:0.17.2'\n"
                "    implementation 'io.github.junkfood02.youtubedl-android:ffmpeg:0.17.2'\n"
                "    implementation 'org.jetbrains.kotlinx:kotlinx-coroutines-android:1.7.3'\n"
                "}\n"
            )
        with open(groovy_path, "w", encoding="utf-8") as f:
            f.write(content)
        print("Configured android/app/build.gradle successfully.")
    else:
        raise FileNotFoundError("Neither build.gradle.kts nor build.gradle found!")


if __name__ == "__main__":
    copy_main_activity()
    configure_manifest()
    configure_proguard()
    configure_gradle()
