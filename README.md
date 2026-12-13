# CS2 Çökme Teşhis ve Düzeltme Aracı

CS2 oynarken bilgisayarın kendiliğinden kapanmasının, CS2'nin ya da Steam'in kapanmasının nedenini Windows kayıtlarından bulur ve düzeltebildiklerini kendisi düzeltir.

## İndir

**[CS2_Teshis_Araci.zip](https://github.com/burak98761234-cpu/cs2-teshis/releases/latest/download/CS2_Teshis_Araci.zip)**

## Kullanım

1. ZIP dosyasına sağ tıkla > "Tümünü ayıkla".
2. Klasördeki `CS2_DUZELT` dosyasına çift tıkla. "Windows bilgisayarınızı korudu" yazarsa: "Ek bilgi" > "Yine de çalıştır".
3. İzin sorulursa **EVET** de.
4. **ENTER** tuşuna bas. Gerisini araç yapar (2-30 dakika). Pencereyi kapatma.
5. Bitince ekranda yazıyorsa bilgisayarı yeniden başlat. Açılan klasördeki `CS2_Teshis_GONDER.zip` dosyasını yardım eden kişiye gönder.

PC oyun sırasında tamamen kapanıyorsa: oynamadan önce `IZLEME_BASLAT` dosyasına çift tıkla, pencereyi kapatmadan oyna. PC kapanınca tekrar açıp `CS2_DUZELT` dosyasını çalıştır; rapor kapanmadan hemen önceki değerleri gösterir.

## Ne yapar

- Ani kapanmaları, mavi ekranları, donanım hatalarını (WHEA), ekran kartı sürücüsü çökmelerini, CS2 ve Steam çökmelerini inceler ve Türkçe rapor hazırlar.
- Önce sistem geri yükleme noktası alır, sonra bulduğu yazılım sorunlarını düzeltir: sanal bellek, Nahimic/Sonic Studio servisleri, açılışta başlayan overlay/RGB programları, riskli CS2 başlatma seçenekleri, Steam önbelleği, Windows sistem dosyaları (DISM + sfc), CS2 dosya doğrulaması.
- Yapılan her şey ve nasıl geri alınacağı `Masaüstü\CS2_Teshis\duzeltmeler_*.txt` dosyasına yazılır.
- BIOS (EXPO/XMP, overclock), güç kaynağı, sıcaklık gibi programın düzeltemeyeceği şeyleri raporda listeler.
