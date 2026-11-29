#!/usr/bin/env bash
# Bağlı Android cihazlara release APK'yı kurar, uygulamayı açar ve logcat'te
# veritabanı göçü hatası arar.
#
# Kullanım:
#   tool/kur_hepsi.sh                        # yalnız TABLETLERE kurar, telefonları atlar
#   tool/kur_hepsi.sh --telefon-yedek-alindi # telefonlara da kurar (önce yedek al!)
#   tool/kur_hepsi.sh --derleme-yok          # APK'yı yeniden derlemez
#   tool/kur_hepsi.sh --profil               # profile APK (com.kocum.kocum.gece, deneme verisi)
#
# Tablet sayılan cihazlar: KOCUM_TABLETLER ortam değişkenindeki seri numaraları (boşlukla ayrılmış,
# ör. KOCUM_TABLETLER="<tablet-seri>"). Değişken yoksa yalnız sistemin kendini "tablet" bildirdiği
# cihazlar (ro.build.characteristics). Listede olmayan her cihaz TELEFON sayılır ve atlanır.
#
# Güvenlik: `adb uninstall` ve `pm clear` HİÇ çalıştırılmaz. İmza uyuşmazlığında
# (INSTALL_FAILED_UPDATE_INCOMPATIBLE) o cihaz için durur; verin yerinde kalır.
# Şema göçü tek yönlüdür: telefona kurmadan önce uygulamadan yedek ZIP al.
set -uo pipefail
cd "$(dirname "$0")/.."

PAKET="com.kocum.kocum"
APK="build/app/outputs/flutter-apk/app-release.apk"
telefon_izin=0
derle=1
tur_derleme="release"
for a in "$@"; do
  case "$a" in
    --telefon-yedek-alindi) telefon_izin=1 ;;
    --derleme-yok) derle=0 ;;
    --profil) tur_derleme="profile" ;;
    *) echo "Bilinmeyen seçenek: $a"; exit 2 ;;
  esac
done

# Cihaz listesi: yalnız "device" durumundakiler.
mapfile -t seriler < <(adb devices -l | awk 'NR>1 && $2=="device" {print $1}')
if [ "${#seriler[@]}" -eq 0 ]; then
  echo "Bağlı cihaz yok (adb devices -l)."
  exit 1
fi

# Tablet mi? Açık liste varsa yalnız o; yoksa sistemin "tablet" özelliği. Ekran boyutuna bakılmaz
# (katlanır telefon tablet sanılmasın).
tablet_mi() {
  local s="$1" ozellik
  if [ -n "${KOCUM_TABLETLER:-}" ]; then
    for t in $KOCUM_TABLETLER; do [ "$t" = "$s" ] && return 0; done
    return 1
  fi
  ozellik=$(adb -s "$s" shell getprop ro.build.characteristics 2>/dev/null | tr -d '\r')
  case "$ozellik" in *tablet*) return 0 ;; esac
  return 1
}

if [ "$tur_derleme" = "profile" ]; then
  PAKET="$PAKET.gece"
  APK="build/app/outputs/flutter-apk/app-profile.apk"
fi
if [ "$derle" -eq 1 ]; then
  echo "== APK derleniyor ($tur_derleme, arm64) =="
  flutter build apk "--$tur_derleme" --target-platform android-arm64 || { echo "Derleme başarısız."; exit 1; }
fi
[ -f "$APK" ] || { echo "APK yok: $APK"; exit 1; }
surum=$(grep -m1 '^version:' pubspec.yaml | awk '{print $2}')
echo "Sürüm: $surum"

hata=0
for s in "${seriler[@]}"; do
  model=$(adb -s "$s" shell getprop ro.product.model | tr -d '\r')
  if tablet_mi "$s"; then tur="tablet"; else tur="telefon"; fi
  echo
  echo "== $s ($model, $tur) =="
  if [ "$tur" = "telefon" ] && [ "$telefon_izin" -ne 1 ]; then
    echo "Atlandı: telefona kurmak için önce yedek al, sonra --telefon-yedek-alindi ver."
    continue
  fi

  cikti=$(adb -s "$s" install -r "$APK" 2>&1)
  echo "$cikti" | tail -n 2
  if echo "$cikti" | grep -q 'INSTALL_FAILED_UPDATE_INCOMPATIBLE'; then
    echo "DUR: imza uyuşmazlığı. Uygulama KALDIRILMADI."
    echo "Yapılacak: uygulamadan yedek ZIP al, bilgisayara kopyala; sonra eski uygulamayı"
    echo "elle kaldırıp bu APK'yı kur ve yedeği geri yükle."
    hata=1
    continue
  fi
  if ! echo "$cikti" | grep -q 'Success'; then
    echo "Kurulum başarısız."
    hata=1
    continue
  fi

  # Günlük silinmez (eski çökme kayıtları kalsın); yalnız bu açılıştan sonrası okunur.
  basla=$(adb -s "$s" shell "date '+%m-%d %H:%M:%S.000'" | tr -d '\r')
  adb -s "$s" shell monkey -p "$PAKET" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  sleep 8
  kurulu=$(adb -s "$s" shell dumpsys package "$PAKET" | tr -d '\r' | awk -F= '/versionName/ {print $2; exit}')
  echo "Kurulu sürüm: $kurulu"
  pid=$(adb -s "$s" shell pidof "$PAKET" | tr -d '\r' | awk '{print $1}')
  if [ -z "$pid" ]; then
    echo "UYARI: uygulama çalışmıyor (açılışta çökmüş olabilir)."
    adb -s "$s" logcat -d -b crash -T "$basla" | tail -n 20
    hata=1
    continue
  fi
  goc=$(adb -s "$s" logcat -d -T "$basla" --pid="$pid" | grep -iE 'migrat|göç|SqliteException|schema|no such (table|column)' | head -n 20)
  if [ -n "$goc" ]; then
    echo "Göç ile ilgili kayıtlar:"
    echo "$goc"
    echo "$goc" | grep -qiE 'exception|error|no such' && hata=1
  else
    echo "Göç hatası görülmedi."
  fi
done
exit "$hata"
