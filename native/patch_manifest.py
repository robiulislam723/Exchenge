#!/usr/bin/env python3
"""Patch the Flutter-generated AndroidManifest with the auto-verify services."""
import sys

manifest, pkg = sys.argv[1], sys.argv[2]
s = open(manifest, encoding="utf-8").read()

PERMS = [
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.FOREGROUND_SERVICE_SPECIAL_USE",
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.RECEIVE_BOOT_COMPLETED",
    "android.permission.WAKE_LOCK",
    "android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS",
]

for perm in PERMS:
    if perm not in s:
        s = s.replace(
            "<application",
            '    <uses-permission android:name="%s"/>\n\n    <application' % perm,
            1,
        )

if "com.binance.dev" not in s:
    # Flutter's template already ships a <queries> block (for PROCESS_TEXT), so
    # append our packages inside it instead of adding a second queries element.
    if "<queries" in s:
        start = s.index("<queries")
        end = s.find(">", start)
        inject = (
            '\n        <package android:name="com.binance.dev" />'
            '\n        <package android:name="com.binance.p2p" />'
        )
        s = s[:end + 1] + inject + s[end + 1:]
    else:
        s = s.replace(
            "<application",
            '    <queries>\n'
            '        <package android:name="com.binance.dev" />\n'
            '        <package android:name="com.binance.p2p" />\n'
            '    </queries>\n\n'
            '    <application',
            1,
        )

services = """        <service
            android:name="{pkg}.VerifyAccessibilityService"
            android:exported="true"
            android:label="Exchange Auto Verify"
            android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE">
            <intent-filter>
                <action android:name="android.accessibilityservice.AccessibilityService" />
            </intent-filter>
            <meta-data
                android:name="android.accessibilityservice"
                android:resource="@xml/accessibility_service_config" />
        </service>

        <service
            android:name="{pkg}.VerifyPollService"
            android:exported="false"
            android:foregroundServiceType="specialUse">
            <property
                android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE"
                android:value="Keeps the merchant Binance order verification running in the background." />
        </service>

        <receiver
            android:name="{pkg}.VerifyBootReceiver"
            android:exported="false">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
            </intent-filter>
        </receiver>

    </application>""".format(pkg=pkg)

if "VerifyAccessibilityService" not in s:
    s = s.replace("    </application>", services, 1)

open(manifest, "w", encoding="utf-8").write(s)
print("manifest patched for", pkg)
