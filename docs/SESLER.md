# Alarm sesleri: kaynak ve lisans

Uygulamadaki bütün sesler bu depoda üretildi (`tool/ses_uret.py`). İnternetten ses kaydı alınmadı:
herkese açık dağıtılan bir uygulamaya konabilecek, lisansı açık Türkçe "otur çalış" tarzı bir kayıt
bulunamadı; gerçek kişilerin, dizilerin ve şarkıların sesi lisanssız kullanılmaz.

| Dosya | Ne | Kaynak |
|---|---|---|
| `kocum_dijital`, `kocum_zil`, `kocum_gong`, `kocum_duduk`, `kocum_yukselen` | tonlar | `ses_uret.py` içindeki hesap; bu depoya ait |
| `kocum_robot_otur`, `kocum_robot_tembel`, `kocum_robot_besdk`, `kocum_robot_telefon` | robot sesiyle kendi cümlelerimiz | espeak-ng ile okundu. Program GPLv3'tür ama çıktısı programın lisansına bağlı değildir; programın kendisi ve ses verisi uygulamaya girmez |
| "Telefonun sesi" | cümleyi o anda telefon okur | telefonda kurulu Türkçe konuşma motoru; uygulamaya ses eklenmez |
| "Telefonun alarm sesi" | sistemin alarm sesi | telefondaki ses; uygulamaya eklenmez |

Yeni ses eklenecekse bu tabloya kaynağı ve lisansı yazılır.
