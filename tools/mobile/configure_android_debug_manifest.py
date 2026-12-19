from pathlib import Path

# This overlay applies to debug builds only. Release builds must use HTTPS.
manifest = Path('android/app/src/debug/AndroidManifest.xml')
manifest.parent.mkdir(parents=True, exist_ok=True)
manifest.write_text(
    '''<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.INTERNET" />
    <application android:usesCleartextTraffic="true" />
</manifest>
''',
    encoding='utf-8',
)
print(f'Configured local HTTP access for Android debug builds: {manifest}')