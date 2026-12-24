# Harmonia OS Kurulum ve Dağıtım Rehberi

Bu rehber, Harmonia OS imajlarının gerçek imza anahtarlarıyla üretilmesi, paketlenmesi ve kilidi açık A/B dinamik bölümlü Android cihazlara (`zorn` / Qualcomm SM8650 vb.) `fastboot` üzerinden kurulması adımlarını açıklar.

## 1. İmza Anahtarlarının Oluşturulması

Test anahtarları yerine gerçek Harmonia AVB (RSA-4096) ve dağıtım imza anahtarlarını üretin (`.build/keys/release/` dizininde saklanır, git'e eklenmez):

```bash
./scripts/gen-keys.sh
```

`scripts/mkimage.sh`, `.build/keys/release/avb_rsa4096.pem` mevcut olduğunda `vbmeta.img` ve `vbmeta_system.img` imajlarını otomatik olarak Harmonia anahtarlarıyla imzalar.

## 2. Cihaz İmajı ve Dağıtım Paketi Üretme

Örnek (`xiaomi/zorn`, `aarch64`):

```bash
# 1) Stok firmware'den proprietary blob'ları çıkarıp APKBUILD üretin:
./device/xiaomi/zorn/extract-files.py /path/to/stock_dump
./scripts/porting/vendor-bp-to-apk.py vendor/xiaomi/zorn --arch aarch64

# 2) Cihaz paketlerini derleyin:
ARCH=aarch64 ./scripts/build-pkg.sh device/xiaomi/sm8650-common
ARCH=aarch64 ./scripts/build-pkg.sh vendor/xiaomi/zorn
ARCH=aarch64 ./scripts/build-pkg.sh device/xiaomi/zorn

# 3) İmajları ve imzalı fastboot dağıtım paketini üretin:
ARCH=aarch64 ./scripts/mkimage.sh zorn
ARCH=aarch64 ./scripts/mkota.sh zorn
```

Çıktılar `out/images/zorn-aarch64/` dizininde oluşur:
- `super.img`, `vbmeta.img`, `vbmeta_system.img`, `init_boot.img`, `boot.img`, `vendor_boot.img`, `dtbo.img`
- `harmonia-zorn-aarch64-fastboot.zip` (+ `.sig` ve `.sha256`)

## 3. Fastboot ile Kurulum (Aşama 7 — Gerçek Cihaz Bring-up)

> **Uyarı:** Bootloader kilidi açık olmalıdır. İlk kurulumda `/data` silinir (`fastboot -w`).

```bash
# Cihazı fastboot moduna alın (Ses Kısma + Güç veya `adb reboot bootloader`)
fastboot devices

# Doğrudan imzalı fastboot paketi ile kurulum:
fastboot -w update out/images/zorn-aarch64/harmonia-zorn-aarch64-fastboot.zip
```

Alternatif olarak bölümleri tek tek flash'lamak için:

```bash
fastboot flash --disable-verity --disable-verification vbmeta out/images/zorn-aarch64/vbmeta.img
fastboot flash --disable-verity --disable-verification vbmeta_system out/images/zorn-aarch64/vbmeta_system.img
fastboot flash init_boot out/images/zorn-aarch64/init_boot.img
fastboot flash boot out/images/zorn-aarch64/boot.img
fastboot flash vendor_boot out/images/zorn-aarch64/vendor_boot.img
fastboot flash dtbo out/images/zorn-aarch64/dtbo.img
fastboot flash super out/images/zorn-aarch64/super.img
fastboot -w
fastboot reboot
```

## 4. Gerçek Cihaz Bring-up Hata Ayıklama (`dmesg` / `pstore`)

Cihaz açılmazsa veya erken aşamada yeniden başlarsa:
1. Recovery veya çalışan bir kernel ile `/sys/fs/pstore/console-ramoops-0` ve `/sys/fs/pstore/dmesg-ramoops-*` dosyalarını alın.
2. Cihaz açılıp seri/USB konsola ulaşırsa `dmesg` ve `hwc-drm-ctl status`, `harmonia-hal-ctl status`, `harmonia-audio-ctl status`, `harmonia-net-ctl status` çıktılarını paylaşın.
