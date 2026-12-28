#!/usr/bin/env bash
# Koçum'un sabit imza anahtarını SENİN bilgisayarında oluşturur ve GitHub deposunun gizli
# ayarlarına (Actions secrets) koyar. Bundan sonraki her APK aynı anahtarla imzalanır, yani
# yeni sürüm eskisinin üstüne kurulur. Bir kez çalıştırılır. Anahtarı ve şifreyi ekrana yazmaz.
# Gerekenler: openssl ve giriş yapılmış GitHub CLI (gh auth login).
set -euo pipefail
umask 077

DEPO="${KOCUM_DEPO:-demirciAQw/kosul--pc}"
KLASOR="${KOCUM_IMZA_KLASORU:-$HOME/kocum-imza-anahtari}"
JKS="$KLASOR/kocum-release.p12"
SIFRE="$KLASOR/sifre.txt"

command -v openssl > /dev/null || { echo "openssl yok, önce onu kur."; exit 1; }
command -v gh > /dev/null || { echo "GitHub CLI (gh) yok, önce onu kur."; exit 1; }
gh auth status > /dev/null 2>&1 || { echo "Önce 'gh auth login' ile giriş yap."; exit 1; }

if [ -e "$JKS" ] && [ -e "$SIFRE" ]; then
  echo "Anahtar zaten var, yenisi yapılmıyor; aynısı GitHub'a konuyor."
elif [ -e "$KLASOR" ]; then
  echo "$KLASOR var ama içindeki anahtar eksik. Bir şey silmedim; klasöre bakıp yeniden dene."
  exit 1
else
  # GitHub'da başka bir anahtar varsa üstüne yazılmaz: eski sürümlerin üstüne kurulum bozulurdu.
  VAR="$(gh secret list -R "$DEPO")"
  if grep -q '^KEYSTORE_BASE64' <<< "$VAR"; then
    echo "GitHub'da zaten bir imza anahtarı var. Değiştirmedim."
    exit 1
  fi
  GECICI="$(mktemp -d)"
  trap 'rm -rf "$GECICI"' EXIT
  openssl rand -hex 24 | tr -d '\n' > "$GECICI/sifre.txt"
  openssl req -x509 -newkey rsa:4096 -sha256 -days 18250 -nodes -subj "/CN=Kocum" \
    -keyout "$GECICI/anahtar.pem" -out "$GECICI/sertifika.pem" 2> /dev/null
  openssl pkcs12 -export -name kocum -inkey "$GECICI/anahtar.pem" -in "$GECICI/sertifika.pem" \
    -passout "file:$GECICI/sifre.txt" -out "$GECICI/kocum-release.p12"
  mkdir -p "$KLASOR"
  cp "$GECICI/kocum-release.p12" "$JKS"
  cp "$GECICI/sifre.txt" "$SIFRE"
fi

base64 < "$JKS" | tr -d '\n' | gh secret set KEYSTORE_BASE64 -R "$DEPO"
gh secret set KEYSTORE_PASSWORD -R "$DEPO" < "$SIFRE"

echo
echo "Tamam. Anahtar GitHub'ın gizli ayarlarında."
echo "Yedeği: $KLASOR"
echo "Bu klasörü kimseyle paylaşma ve silme. Kaybolursa bir kez daha kaldırıp kurman gerekir."
openssl pkcs12 -in "$JKS" -passin "file:$SIFRE" -nokeys 2> /dev/null | openssl x509 -noout -fingerprint -sha256 \
  | sed 's/^.*=/Sertifika parmak izi (gizli değil): /'
