set -x
apk=build/app/outputs/flutter-apk/app-debug.apk
D="flutter drive --verbose -d emulator-5554 --driver test_driver/integration_test.dart --target build/pruebas.dart --use-application-binary $apk"
filtra() { grep -vE 'getprop|Refused|attempt #' | grep -E 'forward|VM Service|vm-service|listening|dds|DDS|adb|Failure|passed|VMServiceFlutterDriver|Exception|flutter \(' | cut -c1-400 | tail -70; }
free -m; adb forward --list; adb reverse --list
echo "=== A sin base"; timeout 90 $D 2>&1 | filtra
echo "=== B solo reverse"; adb reverse tcp:54321 tcp:54321; timeout 90 $D 2>&1 | filtra; adb forward --list
echo "=== C completo"; (sleep 60; adb forward --list; adb devices; free -m; ss -ltnp | head -40) & timeout 120 ./probar.sh emulator-5554 2>&1 | tail -40 | cut -c1-300
exit 1
