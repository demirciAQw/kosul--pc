#!/bin/bash
# indirme_dene.dart APK'sını çalıştırır ve KITAP: satırlarını bekler.
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb logcat -c
adb shell monkey -p com.kocum.kocum -c android.intent.category.LAUNCHER 1 > /dev/null
for i in $(seq 1 240); do
  adb logcat -d -s flutter:V | grep -q 'KITAP: BITTI' && break
  sleep 10
done
adb logcat -d -s flutter:V AndroidRuntime:E | grep -E 'KITAP:|FATAL|Exception' | sed 's/^.*flutter *: *//'
adb logcat -d -s flutter:V | grep -q 'KITAP: BITTI'
