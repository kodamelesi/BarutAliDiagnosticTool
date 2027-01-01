# BarutAli Diagnostic Tool

[English](README.md) | Türkçe

Visual Studio Diagnostic Tools benzeri, RAD Studio 13 için dockable tanılama paneli. Debug edilen programın CPU, bellek ve kaynak kullanımını, donmaları ve nerede donduğunu, exception'ları, bellekte artan sınıfları ve nesnelerini kimin tuttuğunu, kimin oluşturduğunu, HTTP isteklerini ve SQL sorgularını tek panelde gösterir.

![BarutAli Diagnostic Tool: CPU ve bellek grafikleri, Olaylar sekmesinde seçili bir donma ve zamanın geçtiği kod satırları](docs/screenshots/tr/overview.png)

## Özellikler

- **Canlı CPU ve bellek grafiği**: Skia ile çizilir, 1 sn örnekleme, son 10 dakika. Fareyi üzerinde gezdirince o anın değeri görünür. Ölçek kendiliğinden ayarlanır, IDE temasına uyar.
- **Kaynak sayaçları**: GDI, USER, handle ve thread sayısı; yanında sürece bağlanıldığından beri artış. Artış sürüyorsa sızıntı işaretidir. GDI ve USER 8000'i geçince kırmızı olur (Windows sınırı 10000).
- **Ölçüm**: "Ölçümü başlat", işlemi yap, "Ölçümü bitir". Aradaki süre, bellek, handle, GDI, USER, thread, HTTP isteği, sorgu sayısı, toplam sorgu süresi, hata ve donma farkı Ölçümler sekmesine yazılır; grafikte numaralı çizgiyle işaretlenir.
- **Ölçüm karşılaştırma**: Yeni ölçüm bir öncekiyle kendiliğinden karşılaştırılır; başka ikisi için Ctrl ile seçin. Azalan değerler yeşil, artanlar turuncu görünür; %5'ten küçük farklar renklendirilmez. Ölçümler program yeniden başlasa da listede kalır, Delphi kapanınca silinir. Ölçümler birbirinin aynısı çıkmaz: karar vermeden önce aynı işlemi birkaç kez ölçün.
- **Profil**: Ölçüm sürerken ana iş parçacığının çağrı yığını 10 ms'de bir okunur; donma olmasa da zamanın hangi satırlarda geçtiği görülür. Ölçüm bitince Ölçümler sekmesinde seçili ölçümün profili çıkar: programın kendi satırları, süreleri ve yüzdeleriyle ağaç halinde. "CPU %" sütunu sürenin ne kadarında çalıştığını gösterir; düşükse satır bir şeyi (ağ, disk, başka iş parçacığı) bekliyordur. Mesaj beklenen (boşta) süre ağaca girmez. Satırlar ölçüm bittikten birkaç saniye sonra gelir; toplamın %2'sinden kısa satırlar gösterilmez. Panel genişse profil listenin sağında, darsa altında durur. Bir satır seçilince listenin altında, o satırın altında kendi kodunuzun dışında (VCL, üçüncü parti birimler, Windows) geçen sürenin en ağır çağrı zinciri görünür; Delphi kaynağı olan halkaya çift tıklayınca kaynak açılır. Kod temel sınıfta yazılmışsa yordam adının yanına, hangi sınıfın nesnesi için çalıştığı yazılır (`TBaseForm.Load [TCustomerForm]`; optimizasyonsuz derlenmiş 64 bit programlarda). İki ölçüm seçiliyken profilin üstündeki kutudan ikisinin satır satır farkı seçilebilir. **Ölçümü başlat** düğmesindeki ok ayarları açar: profil aç/kapa, örnekleme aralığı (2, 5, 10 ya da 20 ms) ve diğer iş parçacıklarının da örneklenmesi; işlemci harcayan iş parçacıkları aynı kutuda listelenir. HTML rapor da zincirleri, iş parçacıklarını ve seçili iki ölçümün profil farkını içerir.
- **HTML rapor**: "Rapor..." düğmesi paneldeki kayıtları tek dosyaya yazar: özet, bilgisayar bilgileri, karşılaştırma, ölçümler, CPU, bellek ve kaynak sayacı (GDI, USER, handle, thread) grafikleri, donmalar ve kod satırları, hatalar, bellekteki sınıflar, istek çizelgesi (son 40 grup), istek ve sorguların toplamları, yavaş veya hatalı olanlar tek tek, olaylar. İstek ve yanıt gövdeleri, adres parametreleri ve sorgu değerleri rapora yazılmaz. Hata mesajları yazılır; dosyayı göndermeden önce onlara bakın. Raporda açık/koyu tema düğmesi, bölümler arasında gezdiren menü ve grafiklerde farenin üzerindeki anın değeri vardır. Bilgisayar bölümünde bilgisayar adı, Windows, işlemci, bellek, ekran kartı, ekranlar, disk ve Delphi sürümü yazar; Windows kullanıcı adı, IP ve seri numarası yazılmaz.
- **Renk açıklaması**: Grafiklerin altındaki satır işaretlerin anlamını gösterir; fareyi üzerine getirince sınırlar da yazar.
- **Grafik noktaları**: Yavaş veya tekrarlayan kayıtlar turuncu, hatalı HTTP ve SQL kayıtları ile exception'lar kırmızı noktayla grafikte görünür. Fareyi noktaya getirince kaydın özeti çıkar; aynı saniyedekiler tek noktada birleşir (`+2` gibi). Nokta, kaydın panele geldiği, yani isteğin bittiği andır.
- **Çizelge sekmesi**: HTTP isteklerinin zaman çizelgesi. Yarım saniyeden uzun ara vermeden gelen istekler tek grupta toplanır; bu genelde tek bir işlemdir (form açmak gibi). Basamak gibi sağa kayan çubuklar sırayla, alt alta duranlar aynı anda gitmiştir. Sırayla gitmek 200 ms veya daha fazla süre eklediyse grubun başlığı turuncu olur; istek bir öncekinin cevabına bağlı olabilir, her sıra hata değildir. Fareyi üzerine getirince ayrıntı görünür, çift tıklayınca istek Backend sekmesinde açılır. Arama kutusu çizelgeyi de süzer.
- **Backend ayrıntısı**: listeden bir istek seçince altta isteğin gövdesi ve başlıkları ile yanıt görünür. JSON girintili yazılır; üstte yanıtın boyutu ve en uzun listenin kayıt sayısı durur. "Ağaç görünümü" kutusu işaretlenince aynı kayıt, açılıp kapanan satırlar olarak çizilir: üstte metod, adres ve durum kartı, değerler türüne göre renkli, kapalı nesnelerin ilk alanları satırında. Satıra tıklamak açar/kapatır, ok tuşları gezdirir, Ctrl+C seçili satırı kopyalar; sağ tık menüsünden değer ya da düğümün JSON'u (Ctrl+Shift+C) kopyalanır, tüm düğümler açılıp kapatılır. Ayrıntının üstündeki arama kutusu istek ve yanıtta arar: geçen satırlar işaretlenir, kapalı düğümün içindeki eşleşme açılır, Enter sonrakine, Shift+Enter öncekine gider. "cURL" düğmesi ya da listedeki sağ tık menüsü seçili isteği cURL komutu (bash) olarak kopyalar; ajanın gizlediği değerler komutta `***` olarak kalır. **Karşılaştırma**: listede Ctrl ile iki istek seçince ya da sağ tık menüsünden "Önceki yanıtla karşılaştır" deyince (aynı adrese giden bir önceki istek bulunur) ayrıntıda yalnız farklı olan yerler görünür: değişen değerler eskisi ve yenisiyle turuncu, eklenenler yeşil, silinenler kırmızı; üstte iki isteğin saati, durumu ve süresi durur. İsteğin gövdesi ve parametreleri de karşılaştırılır. Nesnelerde alan sırası önemsizdir; listeler sırayla, bütün elemanlar tekil bir `id` alanı taşıyorsa `id`'ye göre eşleştirilir. JSON olmayan gövdelerde yalnız bir tarafta bulunan satırlar gösterilir. Ajan 32.000 karakterden uzun gövdeleri kırpar; gelen kısım yine biçimlendirilir ve ayrıntıda gövdenin tam uzunluğu yazar (`ilk 32.000 (kırpıldı, tamamı 91.591 karakter)`).
- **Donma tespiti**: Program seçilen süreden (250 ms, 500 ms veya 1 sn; Olaylar sekmesindeki kutu) uzun yanıt vermezse Olaylar'a süresiyle yazılır, grafikte kırmızı şeritle işaretlenir. Yanında programın işlem mi yaptığı yoksa beklediği mi (ana iş parçacığının CPU'su) ve o sırada süren en uzun HTTP isteği ile sorgu görünür. Programa kod eklenmez. Açılış ve breakpoint, adımlama, exception duruşları sayılmaz; Delphi'nin kendisi o sırada takıldıysa ve kalan süre sınırın altındaysa donma da yazılmaz.
- **Donmanın yeri**: Program yanıt vermezken ana iş parçacığının çağrı yığını saniyede yaklaşık 15 kez okunur. Olaylar'da donma satırını seçince altta programın kendi satırları, süreleri ve yüzdeleriyle ağaç halinde görünür; "İçeride" sütunu en içteki satırın o sırada neyi beklediğini gösterir. Çift tıklayınca kod açılır. Satırlar, donma bittikten birkaç saniye sonra gelir.
  - Süreler örneklemeyle bulunur, yaklaşıktır; toplamın %5'inden kısa satırlar gösterilmez.
  - Program debug bilgisiyle derlenmiş olmalıdır; map dosyası gerekmez.
  - 32 bit programda çözme bilgisi olmadığı için yığın, dönüş adresleri doğrulanarak okunur; nadiren bir ara satır eksik ya da yanlış çıkabilir (64 bit programda çıkmaz).
  - 32 bit Delphi, 64 bit programın yığınını okuyamaz; donma yazılır ama satırları olmaz. 64 bit Delphi ikisini de okur.
- **Hatalar sekmesi**: Debugger'ın durduğu exception'lar; sınıf, mesaj, programın kendi kodundaki satır ve çağrı yığını. `try..except` ile yutulanlar da görünür. Aynı yerden gelen aynı hata tek satırda sayılır, satıra çift tıklayınca kod açılır. Delphi'nin durmadığı hatalar listelenmez: "Ignore this exception type" denenler, EAbort gibi baştan yok sayılanlar ve **Tools > Options > Debugger** altındaki "Notify on language exceptions" kapalıyken oluşanlar.
- **Bellek sekmesi**: "Nesneleri say" programın belleğindeki nesneleri sınıfına göre sayar; adet, kapladığı yer ve sayımlar arasındaki fark görünür. Sızıntı ararken işlemi bir kez yapıp sayın (ilk seferde önbellekler dolar), sonra işlemi tekrarlayıp yeniden sayın. Son üç sayımın her birinde artan sınıflar turuncu olur ve başa gelir. Çift tıklayınca sınıfın kodu açılır (birim açık projedeyse).
  - Programa kod eklenmez, program durdurulmaz. Program o sırada çalışıyorsa sayı birkaç nesne sapabilir.
  - Boyut yalnız nesnenin kendi bloğudur; nesnenin tuttuğu metin ve diziler ayrı satırlarda toplanır. Artış her zaman sızıntı değildir, önbellek de artar.
  - **Kim tutuyor?**: bir sınıfı seçip düğmeye basın; panel programın belleğinde o sınıfın nesnelerini gösteren nesneleri arar ve sınıfına göre listeler: nasıl tuttuğu (alan, liste / dizi, interface), kaç tutan ve kaç başvuru olduğu. Listenin üstündeki not kaç nesne için tutan bulunamadığını söyler; bunlar sızmıştır ya da yalnızca yerel bir değişkendedir. "(karşılıklı)" yazan satırlar seçilen nesnenin de gösterdiği nesnelerdir, çoğu kendi parçasıdır; onu yaşatmadıkları için listenin sonunda dururlar. Bunun için de programa kod eklenmez.
  - **Kim oluşturuyor?**: programda `DiagAgent.Alloc` birimi gerekir, bkz. [Ajanlar](#ajanlar). Bir sınıfı seçip düğmeye basınca izleme başlar; şüphelendiğiniz işlemi programda yapın, sonra "Oluşturanları göster"e basın: izleme başladıktan sonra oluşturulup hâlâ yaşayan nesneler, onları oluşturan kod satırına göre ve o satırı çağıranlarla birlikte listelenir. Çift tıklayınca kod açılır. Bu arada serbest bırakılan nesneler listeye girmez; kalanlar işlemin geride bıraktıklarıdır. Nesne başına 62 yığın çerçevesi saklanır; RTTI ve JSON kütüphanelerinin içinden kendi kodunuza ulaşmaya yeter.
  - Delphi'nin kendi bellek yöneticisi ve FastMM5 tanınır; başka bellek yöneticisi kullanan program sayılamaz. 32 bit Delphi, 64 bit programı sayamaz; 64 bit Delphi ikisini de sayar.
- **SQL sekmesi**: Uygulamanın (UniDAC, FireDAC, ADO) ve yerelde çalışan API'nin (Prisma, mssql) sorguları; süre, satır sayısı, parametreler ve hata. Seçilen süre ve üstü (100 ms ile 5 sn arası, varsayılan 500 ms; filtre satırındaki "Yavaş" kutusu) yavaş sayılır. Aynı sorgu 1 saniyeden kısa aralıklarla 5 kez çalışırsa `×5` diye işaretlenir ve Olaylar'a yazılır. Ajan eklenmesi gerekir, aşağıya bakın.
- **Arama ve filtre**: Olaylar, Backend, SQL, Hatalar ve Bellek listelerinde arama; Backend'de yalnız hatalı veya yavaş istekler (sınır "Yavaş" kutusundan seçilir, varsayılan 1 sn), SQL'de yalnız hatalı, yavaş veya tekrarlayan sorgular.
- **Dar görünüm**: durum satırının sağındaki ▲ düğmesi grafikleri ve sayaçları gizler, yerine tek satırlık bir şerit koyar: CPU, bellek, GDI, USER, handle ve thread; her birinin son değeri ve son bir dakikanın küçük grafiği. Yer listelere kalır. Şeride tıklayınca grafikler geri gelir; tercih hatırlanır.
- **Duraklat / Temizle**: Duraklatılınca grafik ve listeler donar; bu sırada gelen kayıtlar "Devam et" ile listeye eklenir.
- **Olay zaman çizelgesi**: Süreç başlama/bitme, breakpoint ekleme/silme olayları.
- Panel IDE'ye dock edilebilir; yerleşimi desktop ile birlikte saklanır.
- **IDE entegrasyonu**: Eklenti ikonu splash screen'de, Tools menüsünde ve **Help > About** eklenti listesinde görünür (`DiagToolIcons.rc` ile gömülür; ikonlar `icons/make-icons.ps1` ile üretilir).
- **Dil**: Arayüz ve HTML rapor İngilizce ve Türkçedir. Windows arayüz dili Türkçeyse Türkçe, değilse İngilizce görünür; aşağıdaki **Dil** bölümüne bakın.

## Ekran görüntüleri

| | |
|---|---|
| ![SQL sekmesi: arka arkaya 6 kez çalışan bir sorgu ve parametreleri](docs/screenshots/tr/sql.png) | ![Backend sekmesi: bir POST isteği ve ağaç görünümünde yanıtı](docs/screenshots/tr/backend.png) |
| **SQL**: tekrarlanan sorgular işaretlenir; ayrıntıda parametreler görünür. | **Backend**: HTTP istekleri durum, süre, istek ve yanıtla. |
| ![Çizelge sekmesi: işlem başına gruplanmış, sırayla çalışan istekler](docs/screenshots/tr/timeline.png) | ![Ölçümler sekmesi: iki ölçüm ölçü ölçü karşılaştırılmış](docs/screenshots/tr/measurements.png) |
| **Çizelge**: istekler işlem başına gruplanır; merdiven, sırayla çalıştıklarını gösterir. | **Ölçümler**: bir işlemi iki kez ölçün ve karşılaştırın. |
| ![Bellek sekmesi: artan bir sınıf seçili, altında nesnelerini tutan sınıflar](docs/screenshots/tr/memory.png) | ![Grafikler şeride katlanmış Bellek sekmesi: izlenen sınıfın yaşayan nesnelerini oluşturan satırlar](docs/screenshots/tr/creators.png) |
| **Bellek, kim tutuyor**: nesneleri iki kez sayıp hangi sınıfların büyüdüğünü görün, sonra kimin tuttuğunu sorun. | **Bellek, kim oluşturuyor**: hâlâ yaşayan nesneleri oluşturan kod satırları. Burada grafikler dar görünümdeki şeride katlanmış. |
| ![HTML rapor: özet, bilgisayar bilgileri ve karşılaştırma](docs/screenshots/tr/report.png) | ![Ölçümler sekmesi: bir ölçümün profili kod satırlarının ağacı olarak, altında seçili satırın çağrı zinciri](docs/screenshots/tr/profile.png) |
| **HTML rapor**: hepsi paylaşılabilir tek bir dosyada. || **Profil**: donma olmasa da bir ölçümde zamanın hangi satırlarda geçtiği. |

Ekran görüntüleri, yerel bir test API'si ve bellekteki bir SQLite veritabanıyla çalışan küçük bir demo programla alındı.

## Kurulum

Gereken: RAD Studio 13 (Delphi 13 Florence) veya üstü. Skia, Delphi 13 ile gelen `Skia.Package.VCL` paketinden kullanılır; başka bir bileşen gerekmez.

Daha eski Delphi sürümleri desteklenmez. Kod Skia'ya, Delphi 11'in yüksek DPI splash/About arayüzüne ve satır içi değişkenlere dayandığı için Delphi 11 veya 12'ye taşınabilir; projeyi forklayıp geliştirebilir ya da pull request açabilirsiniz.

1. `BarutAliDiagnosticTool.dproj`'u RAD Studio 13'te aç.
2. Project Manager'da pakete sağ tıklayıp **Install** de. 64 bit IDE (`bds.exe` 64 bit) kullanıyorsan önce platformu **Windows 64-bit** yap.

Komut satırından: `msbuild BarutAliDiagnosticTool.dproj /p:Config=Release /p:Platform=Win32` (64 bit IDE için `/p:Platform=Win64`). BPL `C:\Users\Public\Documents\Embarcadero\Studio\37.0\Bpl` altına yazılır; IDE'de **Component > Install Packages > Add** ile ekle.

## Kullanım

**Tools > BarutAli Diagnostic Tool** menüsünden paneli aç. Debug başlatınca (F9)
panel sürece otomatik bağlanır; süreç kapanınca grafik dondurulur.

Açık bırakılan panel, F9 ile Debug Layout'a geçince de açık kalır; X ile kapatılırsa kendiliğinden açılmaz. Delphi açılışında yerine gelmesi için paneli kenetleyip **View > Desktops > Save Desktop** ile düzeni kaydet.

İki Delphi aynı anda açıksa her programın Backend ve SQL kayıtları kendisini debug eden Delphi'nin paneline gider; bunun için programın güncel ajanla derlenmiş olması gerekir. Eski ajanla derlenmiş programların ve debug edilmeyen programların (ör. yerel API) kayıtları paneli önce açılan Delphi'ye gider; öteki panelin durum satırında "veri kanalı başka IDE'de" yazar. Delphi yönetici olarak çalışsa da aynı kullanıcının yetkisiz başlattığı programlar kayıt gönderebilir.

## Örnek projeler

`samples` klasöründe paneli kendi projene dokunmadan denemen için üç küçük VCL programı var. `samples/BarutAliDiagSamples.groupproj` dosyasını aç, bir örnek seç, panel açıkken F9 ile başlat ve düğmelerine bas. Başka bir şeye gerek yok: veritabanı bellekte çalışan SQLite, HTTP örneği de kendi test API'sini 127.0.0.1 üzerinde başlatıyor.

| Örnek | Düğmeler | Nereye bakılır |
|---|---|---|
| `FreezeDemo` | Meşgul döngü, Sleep, bir iş parçacığını bekleme, listede tutulan nesneler, sızan GDI bitmap'leri, yakalanan istisnalar | Donmalar ve kod satırları, CPU, Bellek, GDI sayacı, Hatalar, Ölçümler |
| `SqlDemo` | Parametreli hızlı sorgu, N+1 sorgular, yavaş sorgu, yinelenen anahtar hatası, Edit/Post, bir transaction içinde 500 insert | SQL sekmesi; yavaş sorgu aynı zamanda donma olarak görünür |
| `RestDemo` | Giriş, GET, ana thread'de yavaş GET, 404, 500, bağlantı reddi, arka planda istek | Backend sekmesi; şifre, token ve Authorization başlığı `***` olarak görünür |

`SqlDemo`, FireDAC ajanını [Ajanlar](#ajanlar) bölümünde anlatıldığı gibi kullanır; `RestDemo` ise `DiagExecute` / `DiagExecuteAsync` çağırır. Ajan klasörü her örneğin search path'inde tanımlı.

## Ajanlar

Backend ve SQL sekmeleri, izlenen programa eklenen ajanlarla dolar. Kayıtlar yalnızca bu bilgisayardaki panele gider. Panel kapalıyken bir şey gönderilmez. HTTP kayıtlarında token, şifre, API anahtarı, çerez ve 6 haneli 2FA kodu `***` olarak gösterilir. Alan adından anlaşılmayan gizli değerler ve SQL parametreleri maskelenmez.

**UniDAC kullanan Delphi uygulaması**: `agent` klasörünü projenin arama yoluna ekleyin, `.dpr` dosyasının `uses` listesine yazın:

```pascal
{$IFDEF DEBUG} DiagAgent.UniDac, {$ENDIF}
```

**FireDAC kullanan Delphi uygulaması**: aynı şekilde, `DiagAgent.FireDac` yazın:

```pascal
{$IFDEF DEBUG} DiagAgent.FireDac, {$ENDIF}
```

FireDAC izlemesi her bağlantıda `MonitorBy` parametresi ister. Ajan bunu bağlantı açılmadan hemen önce `Custom` yapar, bağlantılara elle bir şey eklemek gerekmez. `MonitorBy=FlatFile` veya `Remote` verilmiş bağlantılar olduğu gibi bırakılır ve onların sorguları gelmez. Programda FireDAC'ın kendi `TFDMoniCustomClientLink`'i varsa o da çalışmaya devam eder, ama `Tracing`'i kapatılırsa ajan da kayıt alamaz. Havuzlu (`Pooled`) bağlantıların sorguları gelmezse connection definition'a `MonitorBy=Custom` ekleyin. `DoConnect`'i kendisi ezen bir `TFDConnection` alt sınıfında da `MonitorBy=Custom` elle verilmelidir.

**ADO (dbGo) kullanan Delphi uygulaması**: aynı şekilde, `DiagAgent.Ado` yazın:

```pascal
{$IFDEF DEBUG} DiagAgent.Ado, {$ENDIF}
```

Ajan, `TADOConnection` bağlanınca ADO bağlantısına ikinci bir olay dinleyicisi ekler; uygulamanın kendi `OnWillExecute` ve `OnExecuteComplete` olayları etkilenmez. Yalnız bir `TADOConnection` üzerinden çalışan sorgular gelir; `Connection` yerine kendi `ConnectionString`'i verilmiş dataset ve komutlar görünmez. Sorgu metni ve parametreler Delphi bileşenlerinden alınır, ADO'nun parametre listesine dokunulmaz. `TADOCommand`'da SQL, ADO'ya giden `?`'li haliyle görünür.

**HTTP istekleri**: `RESTRequest.Execute` yerine `DiagExecute(RESTRequest)` (`DiagAgent.Rest`).

**Nesneleri kim oluşturuyor**: `uses` listesine `DiagAgent.Alloc` ekleyin (başka bir bellek
yöneticisi, örneğin FastMM kullanıyorsanız ondan sonra). Bellek sekmesinde bir sınıfı seçip
**Kim oluşturuyor?** düğmesine basın, işlemi programda yapın, sonra **Oluşturanları göster**e
basın: izleme başladıktan sonra oluşturulup hâlâ yaşayan nesneler, oluşturuldukları kaynak
satırına göre listelenir. İzleme kapalıyken birimin ölçülebilir bir maliyeti yoktur. FastMM5 ile de
çalışır; yalnız `FastMM_EnterDebugMode` bu birim yüklendikten sonra çağrılırsa `False` döner ve hata
ayıklama kipi açılmaz. Kipi bu birimden önce yüklenen bir birimin `initialization` bölümünde açın.

**Yerelde çalışan Node.js API**: `agent/diag-agent.js` dosyasını projeye kopyalayın:

```js
const diag = require('./diag-agent');
diag.prisma(prisma, 'app');        // log: [{emit: 'event', level: 'query'}, ...] gerekir
diag.pool(reportPool, 'reports');  // mssql ConnectionPool
```

`NODE_ENV=production` iken ve Windows dışında kendiliğinden kapalıdır. Uzaktaki (dev veya canlı) API'nin sorguları görünmez; API'nin aynı bilgisayarda çalışması gerekir.

Ajanlar panelle `\\.\pipe\BarutAliDiagTool` adlı named pipe üzerinden konuşur.

Süre, sunucunun ilk yanıtına kadardır. UniDAC, FireDAC ve ADO'da SELECT için satır sayısı gösterilmez. ADO'da süre, istemci tarafı imleçte (varsayılan `clUseClient`) satırların çekilmesini de kapsayabilir. FireDAC'ta `Post`/`Delete` ile çalışan güncellemeler tablo adıyla gelir, örneğin `CUSTOMER (Update)`. Prisma satır sayısı vermez; Prisma'nın hatası sorgudan ayrı bir satırda çıkar.

## MCP sunucusu

`mcp/diag-mcp.js`, panelin gösterdiklerini bir yapay zekâ asistanına (Claude Code ve diğer MCP istemcileri) açar. Asistan bir değişiklikten sonra isteklerin, sorguların, donmaların ve ölçümlerin sayılarını panelden kendisi okur; ekran görüntüsü ya da kopyala-yapıştır gerekmez.

Kayıt (Claude Code, bütün projeler için):

```
claude mcp add --scope user barutali-diagnostic-tool -- node "C:\...\BarutAliDiagnosticTool\mcp\diag-mcp.js"
```

Betik kendini bu kullanıcıda kurulu olan ajanlara da (Claude Code, Cursor, Gemini CLI, Codex) ekleyebilir; `--unregister` geri çıkarır. Yalnızca kendi kaydına dokunur.

```
node "C:\...\BarutAliDiagnosticTool\mcp\diag-mcp.js" --register
```

Panel açık ve program debug altında olmalıdır. Bağımlılığı yoktur; Node.js 18 veya üstü yeter.

| Araç | Ne yapar |
|---|---|
| `diag_status` | İzlenen süreç, son CPU/bellek/sayaç değerleri, toplamlar ve sınırlar |
| `diag_requests`, `diag_request` | Backend istekleri (özet liste); tek isteğin gövdeleri |
| `diag_queries`, `diag_query` | SQL sorguları (özet liste); tek sorgunun metni ve parametreleri |
| `diag_events`, `diag_event` | Olaylar; bir donmanın sırasında olanlar ve kod satırları |
| `diag_errors` | Exception'lar ve çağrı yığınları |
| `diag_memory`, `diag_count_objects` | Sınıflara göre nesne sayıları; yeni sayım başlatır |
| `diag_find_holders` | Bir sınıfın nesnelerini kimin tuttuğunu arar; sonuç `diag_memory` yanıtının `holders` bölümünde |
| `diag_find_creators` | Bir sınıfın yaşayan nesnelerini hangi satırların oluşturduğunu gösterir: ilk çağrı izlemeyi başlatır, ikincisi okur; sonuç `diag_memory` yanıtının `creators` bölümünde |
| `diag_measurements`, `diag_measure` | Ölçümler ve karşılaştırma; ölçümü başlatır/bitirir (profil seçeneklerini de ayarlar: aç/kapa, aralık, diğer iş parçacıkları) |
| `diag_profile` | Bir ölçümün profili: ölçüm sürerken ana iş parçacığında zamanın geçtiği kod satırları, süre ve işlemci zamanıyla; kendi kodun dışındaki çağrı zinciri, diğer iş parçacıkları ve başka bir ölçümle fark |
| `diag_clear`, `diag_report` | Paneli temizler; HTML raporu kaydeder |

Panel, `\.\pipe\BarutAliDiagToolQuery-<IDE PID>` adlı bir kanaldan yanıt verir; kanalı yalnız bu bilgisayarda aynı Windows kullanıcısı açabilir. Listeler özet döner; gövdeler yalnız tek kayıt istendiğinde gelir. Ajanın tanıdığı gizli değerler `***` olarak gelir, ama istek ve yanıtlardaki iş verisi asistana gider: gizli veriyle çalışırken bunu göz önünde bulundurun. İki Delphi'de panel açıksa program izleyen seçilir; ikisi de izliyorsa araca `ide` (IDE'nin PID'i) verilir.

## Birimler

| Birim | Görev |
|---|---|
| `BarutAliDiag.Errors` | Exception durduğunda sınıf, mesaj ve çağrı yığınını okur |
| `BarutAliDiag.Freeze` | Programın yanıt verip vermediğini ölçen iş parçacığı |
| `BarutAliDiag.Stack` | Ana iş parçacığının çağrı yığınını dışarıdan okur (32 ve 64 bit) |
| `BarutAliDiag.Hotspot` | Okunan yığınları kod satırlarına çevirir, süreye göre ağaç yapar |
| `BarutAliDiag.Profile` | Ölçüm sürerken ana iş parçacığının yığınını sabit aralıkla okur (profil) |
| `BarutAliDiag.Heap` | Programın belleğindeki nesneleri dışarıdan sayar, sayımları karşılaştırır, bir sınıfın nesnelerini kimin tuttuğunu arar |
| `BarutAliDiag.Alloc` | `DiagAgent.Alloc` biriminin kaydettiği oluşturulma yığınlarını okur, yaşayan nesneleri oluşturan satıra göre gruplar |
| `BarutAliDiag.Measure` | Ölçüm değerleri ve iki ölçümün karşılaştırılması |
| `BarutAliDiag.Report` | HTML rapor yazıcısı; görünüşü `report/report.css`, betiği `report/report.js`. Pakete gömülürler, değişince `DiagToolIcons.res` yeniden üretilir |
| `BarutAliDiag.PcInfo` | Rapordaki bilgisayar ve Delphi sürümü bilgileri |
| `BarutAliDiag.Icons` | Düğme ikonları; SVG'ler `icons/buttons` altında, değişince `brcc32 -foDiagToolIcons.res DiagToolIcons.rc` |
| `BarutAliDiag.Sampler` | GetProcessTimes / GetProcessMemoryInfo ile PID örnekleme |
| `BarutAliDiag.Graph` | Skia ile çizilen grafikler, sayaç kartları ve dar görünüm şeridi |
| `BarutAliDiag.Timeline` | Çizelge sekmesindeki istek çizelgesi |
| `BarutAliDiag.Form` | Dockable panel (grafikler, olay, Backend, SQL ve ölçüm listeleri) |
| `BarutAliDiag.PipeServer` | Ajanlardan gelen kayıtları dinler, birden çok istemci bağlanabilir |
| `BarutAliDiag.Json` | Backend ayrıntısındaki JSON'u girintiler ya da ağaç görünümü için ayrıştırır, ajan gövdeyi kırpmış olsa da; istek satırlarını sadeleştirir |
| `BarutAliDiag.JsonView` | Backend ayrıntısının Skia ile çizilen ağaç görünümü: üstte metod, adres ve durum kartı, altında açılıp kapanan satırlar |
| `BarutAliDiag.Notifier` | IOTADebuggerNotifier — süreç/breakpoint olayları |
| `BarutAliDiag.Lang` | Dil desteği: İngilizce kaynak metinler ve Türkçe karşılıkları |
| `BarutAliDiag.Register` | Menü + ikon, splash/about kaydı, desktop kaydı, notifier kurulumu |
| `agent/DiagAgent.Http` | Uygulama tarafı: panele kayıt gönderir |
| `agent/DiagAgent.Rest` | Uygulama tarafı: `TRESTRequest` sarmalayıcısı |
| `agent/DiagAgent.UniDac` | Uygulama tarafı: UniDAC sorguları |
| `agent/DiagAgent.FireDac` | Uygulama tarafı: FireDAC sorguları |
| `agent/DiagAgent.Ado` | Uygulama tarafı: ADO (dbGo) sorguları |
| `agent/DiagAgent.Alloc` | Uygulama tarafı: izlenen sınıfın oluşturulma yığınlarını kaydeder |
| `agent/diag-agent.js` | Node.js API tarafı: Prisma ve mssql sorguları |

## Dil

Dil, paket yüklenirken bir kez seçilir. Windows arayüz dili Türkçeyse Türkçe, değilse İngilizce kullanılır. Elle seçmek için registry'ye `Language` değeri (`en`, `tr` veya `auto`) yazılıp Delphi yeniden başlatılır:

```
HKEY_CURRENT_USER\Software\Embarcadero\BDS\37.0\BarutAliDiagTool
  Language = en
```

## Yol haritası

- Donma dışında da çalışan örneklemeli profiler

## Katkı

Hata bildirimleri, öneriler ve pull request'ler [GitHub](https://github.com/kodamelesi/BarutAliDiagnosticTool) üzerinden kabul edilir. Yeni çeviriler `BarutAliDiag.Lang.pas` dosyasına eklenir.

`docs/screenshots` altındaki ekran görüntülerini `tools/screenshots/update-screenshots.ps1` üretir: paketi derler, Delphi'yi geçici bir profilde küçük bir sürücü paketiyle başlatır, `OrderDesk` demosunu debugger altında çalıştırır ve her sekmenin, profilin ve HTML raporun görüntüsünü İngilizce ve Türkçe olarak kaydeder. Kendi Delphi ayarlarınıza dokunmaz. Panelin görünüşünü değiştiren bir değişiklikten sonra çalıştırın ve görüntüleri commit etmeden önce kontrol edin.

## Lisans

[MIT](LICENSE)
