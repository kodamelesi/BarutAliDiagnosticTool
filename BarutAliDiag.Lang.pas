unit BarutAliDiag.Lang;

{ Language support. The source texts are English and are the dictionary keys:
  Tx('Clear') returns the text in the active language. English is the default;
  a text without a translation stays English, so a missing entry never breaks
  the UI. Format placeholders (%s, %d) are kept in the translations:
  Format(Tx('Errors (%d)'), [N]).

  The active language is chosen once, when the package loads:
    1. the "Language" value ('en', 'tr' or 'auto') under
       HKCU\<IDE registry key>\BarutAliDiagTool,
    2. if missing or 'auto': Turkish when the Windows display language is
       Turkish, otherwise English.
  The dictionary is built at load time and only read afterwards, so Tx is safe
  to call from background threads. }

interface

uses
  System.Classes;

type
  TDiagLang = (dlEN, dlTR);

{ English source text in the active language. }
function Tx(const S: string): string;
function ActiveLang: TDiagLang;
{ 'en' or 'tr', e.g. for the lang attribute of the HTML report. }
function LangCode: string;
{ Translates the Caption, Hint and TextHint properties, list view columns,
  combo box items and dialog titles/filters of AOwner and its components
  (texts set in the .dfm). Does nothing when the active language is English. }
procedure TranslateComponents(AOwner: TComponent);
{ Month and day names of the active language, for dates written as words
  (d mmmm yyyy). Numbers keep the user's own Windows settings. }
function LangDateText(const AFormat: string; ADate: TDateTime): string;

implementation

uses
  System.SysUtils, System.TypInfo, System.Generics.Collections, System.Win.Registry,
  Winapi.Windows, Vcl.ComCtrls, Vcl.StdCtrls, Vcl.Dialogs, ToolsAPI;

var
  GActive: TDiagLang = dlEN;
  GTable: TDictionary<string, string> = nil;

function ActiveLang: TDiagLang;
begin
  Result := GActive;
end;

function LangCode: string;
begin
  if GActive = dlTR then
    Result := 'tr'
  else
    Result := 'en';
end;

function LangDateText(const AFormat: string; ADate: TDateTime): string;
var
  FS: TFormatSettings;
begin
  if ActiveLang = dlTR then
    FS := TFormatSettings.Create('tr-TR')
  else
    FS := TFormatSettings.Create('en-US');
  Result := FormatDateTime(AFormat, ADate, FS);
end;

function Tx(const S: string): string;
begin
  if (GActive = dlEN) or (GTable = nil) or not GTable.TryGetValue(S, Result) then
    Result := S;
end;

function ConfiguredLanguage: string;
var
  Services: IOTAServices;
  R: TRegistry;
begin
  Result := '';
  if not Supports(BorlandIDEServices, IOTAServices, Services) then
    Exit;
  R := TRegistry.Create(KEY_READ);
  try
    R.RootKey := HKEY_CURRENT_USER;
    if R.OpenKeyReadOnly(Services.GetBaseRegistryKey + '\BarutAliDiagTool') and
       R.ValueExists('Language') then
      Result := LowerCase(Trim(R.ReadString('Language')));
  except
    Result := '';
  end;
  R.Free;
end;

procedure ResolveLanguage;
var
  C: string;
begin
  C := ConfiguredLanguage;
  if C.StartsWith('tr') then
    GActive := dlTR
  else if C.StartsWith('en') then
    GActive := dlEN
  else if GetUserDefaultUILanguage and $3FF = $1F then // LANG_TURKISH
    GActive := dlTR
  else
    GActive := dlEN;
end;

procedure TranslateStrProp(AObj: TObject; const AProp: string);
var
  Info: PPropInfo;
  S: string;
begin
  Info := GetPropInfo(AObj, AProp);
  if (Info = nil) or not (Info.PropType^.Kind in [tkUString, tkString, tkLString, tkWString]) then
    Exit;
  S := GetStrProp(AObj, Info);
  if S <> '' then
    SetStrProp(AObj, Info, Tx(S));
end;

procedure TranslateObject(AObj: TObject);
var
  i, Index: Integer;
begin
  TranslateStrProp(AObj, 'Caption');
  TranslateStrProp(AObj, 'Hint');
  TranslateStrProp(AObj, 'TextHint');
  if AObj is TListView then
    for i := 0 to TListView(AObj).Columns.Count - 1 do
      TListView(AObj).Columns[i].Caption := Tx(TListView(AObj).Columns[i].Caption)
  else if AObj is TComboBox then
  begin
    Index := TComboBox(AObj).ItemIndex;
    for i := 0 to TComboBox(AObj).Items.Count - 1 do
      TComboBox(AObj).Items[i] := Tx(TComboBox(AObj).Items[i]);
    TComboBox(AObj).ItemIndex := Index;
  end
  else if AObj is TOpenDialog then
  begin
    TOpenDialog(AObj).Title := Tx(TOpenDialog(AObj).Title);
    TOpenDialog(AObj).Filter := Tx(TOpenDialog(AObj).Filter);
  end;
end;

procedure TranslateComponents(AOwner: TComponent);
var
  i: Integer;
begin
  if GActive = dlEN then
    Exit;
  TranslateObject(AOwner);
  for i := 0 to AOwner.ComponentCount - 1 do
    TranslateObject(AOwner.Components[i]);
end;

procedure Add(const AEN, ATR: string);
begin
  GTable.AddOrSetValue(AEN, ATR);
end;

procedure BuildTable;
begin
  Add('Freeze', 'Donma');
  Add('Error', 'Hata');
  Add('Repeated query', 'Tekrarlayan sorgu');
  Add('%.1f s', '%.1f sn');
  Add('closed without responding', 'yanıt vermeden kapandı');
  Add('program was busy', 'program işlem yapıyordu');
  Add('both busy and waiting', 'hem işlem hem bekleme');
  Add('program was waiting', 'program bekliyordu');
  Add('No process monitored — start debugging.', 'İzlenen süreç yok — debug başlatın.');
  Add('Monitoring: %s (PID %d)', 'İzleniyor: %s (PID %d)');
  Add('Attaching to process...', 'Sürece bağlanılıyor...');
  Add('Process started', 'Süreç başladı');
  Add('Could not open PID %d — will retry', 'PID %d açılamadı — yeniden denenecek');
  Add('Warning', 'Uyarı');
  Add('OpenProcess failed for PID %d', 'PID %d için OpenProcess başarısız');
  Add('Process ended', 'Süreç sonlandı');
  Add('Ended: %s — graph frozen.', 'Sonlandı: %s — grafik donduruldu.');
  Add('Error / slow / repeated', 'Hata / yavaş / tekrar');
  Add('Growing only', 'Yalnız artanlar');
  Add('Errors / slow only', 'Yalnız hata / yavaş');
  Add('Resume', 'Devam et');
  Add('Pause', 'Duraklat');
  Add('Clear', 'Temizle');
  Add('Report...', 'Rapor...');
  Add('Memory', 'Bellek');
  Add('Stop measuring (%d:%.2d)', 'Ölçümü bitir (%d:%.2d)');
  Add('Start measuring', 'Ölçümü başlat');
  Add('Measurement finished', 'Ölçüm bitti');
  Add('#%d ended because the process closed; the last sample was used', '#%d süreç kapandığı için bitti; son örnek kullanıldı');
  Add('Counting...', 'Sayılıyor...');
  Add('Count objects', 'Nesneleri say');
  Add('Do the suspected action once and count; then repeat the action and count again. A leaking class grows with every count.', 'Şüphelendiğiniz işlemi bir kez yapıp sayın; sonra işlemi tekrarlayıp yeniden sayın. Sızan sınıf her sayımda artar.');
  Add('Count %d: %.0n objects, %.1f MB.', '%d. sayım: %.0n nesne, %.1f MB.');
  Add(' Repeat the action and count again.', ' İşlemi tekrarlayıp yeniden sayın.');
  Add(' Grown: %d', ' Artan: %d');
  Add(', growing in every count: %d.', ', her sayımda artan: %d.');
  Add('. Repeat once more and count.', '. Bir kez daha tekrarlayıp sayın.');
  Add(' Part of the memory could not be read; the count may be incomplete.', ' Belleğin bir kısmı okunamadı, sayı eksik olabilir.');
  Add('Diagnostics-', 'Tanilama-');
  Add('#Count', '#Sayı');
  Add('#Total (ms)', '#Toplam (ms)');
  Add('#Average (ms)', '#Ortalama (ms)');
  Add('#Longest (ms)', '#En uzun (ms)');
  Add('#Errors', '#Hata');
  Add('#Rows', '#Satır');
  Add('#In a row', '#Art arda');
  Add('Showing the %d entries with the longest total time; %d more not shown.', 'Toplam süresi en uzun %d kayıt gösteriliyor; %d kayıt daha var.');
  Add('Summary', 'Özet');
  Add('Metric', 'Ölçü');
  Add('Value', 'Değer');
  Add('Graph range', 'Grafik aralığı');
  Add('average %.1f%%, peak %.1f%%', 'ortalama %%%.1f, en çok %%%.1f');
  Add('%.1f MB at start, %.1f MB at end, peak %.1f MB', 'başta %.1f MB, sonda %.1f MB, en çok %.1f MB');
  Add('HTTP requests', 'HTTP isteği');
  Add('%d requests, %d failed, %.0f ms in total', '%d istek, %d hatalı, toplam %.0f ms');
  Add('SQL queries', 'SQL sorgusu');
  Add('%d queries, %d failed, %.0f ms in total', '%d sorgu, %d hatalı, toplam %.0f ms');
  Add('%d kinds, %d times', '%d çeşit, %d kez');
  Add('%d times, %.1f s in total', '%d kez, toplam %.1f sn');
  Add('Freezes', 'Donmalar');
  Add('freezes', 'donma');
  Add('total time', 'toplam süre');
  Add('longest', 'en uzunu');
  Add('not responding', 'yanıt vermedi');
  Add('%d HTTP requests, longest %s', '%d HTTP isteği, en uzunu %s');
  Add('%d SQL queries, longest %s', '%d SQL sorgusu, en uzunu %s');
  Add('Line with the most time, %d%%', 'En çok zaman geçen satır, %%%d');
  Add('Location', 'Yer');
  Add('Routine', 'Yordam');
  Add('Inside', 'İçeride');
  Add('%.*f GB free, %d%% used', '%.*f GB boş, %%%d dolu');
  Add('Computer', 'Bilgisayar');
  Add('up %s, ', '%s önce açıldı, ');
  Add(', remote desktop', ', uzak masaüstü');
  Add('Operating system', 'İşletim sistemi');
  Add('Processor', 'İşlemci');
  Add('%d cores, %d threads, %.1f GHz', '%d çekirdek, %d iş parçacığı, %.1f GHz');
  Add('Graphics card', 'Ekran kartı');
  Add('Display', 'Ekran');
  Add('objects', 'nesne');
  Add('memory used', 'kapladıkları yer');
  Add('Resource counters', 'Kaynak sayaçları');
  Add('Counter', 'Sayaç');
  Add('#Start', '#Başta');
  Add('#End', '#Sonda');
  Add('#Change', '#Fark');
  Add('#Min', '#En az');
  Add('#Max', '#En çok');
  Add('#Limit', '#Sınır');
  Add('Start: the moment the panel attached to the program. The graphs below do not start at zero, so small increases are visible too.', 'Başta: programa bağlanıldığı an. Aşağıdaki grafiklerin ekseni sıfırdan başlamaz, küçük artışlar da görünür.');
  Add('Timeline', 'Çizelge');
  Add('Requests with no gap longer than half a second are grouped; newest first. Bars shifting to the right ran one after another, bars stacked under each other ran at the same time. Orange title: running the requests one after another added 200 ms or more.', 'Yarım saniyeden uzun ara vermeden gelen istekler bir aradadır; en yeni üstte. Sağa kayan çubuklar sırayla, alt alta duranlar aynı anda gitmiştir. Turuncu başlık: istekler sırayla gittiği için 200 ms veya daha fazla süre eklenmiş.');
  Add('Showing the last %d groups; %d older groups not shown.', 'Son %d grup gösteriliyor; daha eski %d grup var.');
  Add('Slow and failed requests', 'Yavaş ve hatalı istekler');
  Add('Time', 'Saat');
  Add('Method', 'Metod');
  Add('Address', 'Adres');
  Add('#Status', '#Durum');
  Add('Showing the %d longest entries; %d more not shown.', 'En uzun %d kayıt gösteriliyor; %d kayıt daha var.');
  Add('Slow and failed queries', 'Yavaş ve hatalı sorgular');
  Add('Source', 'Kaynak');
  Add('Query', 'Sorgu');
  Add('Events', 'Olaylar');
  Add('Event', 'Olay');
  Add('Details', 'Ayrıntı');
  Add('No program monitored', 'Program izlenmedi');
  Add('%d min ', '%d dk ');
  Add('%d s monitored', '%d sn izlendi');
  Add('Comparison: measurement %d and %d', 'Karşılaştırma: ölçüm %d ve %d');
  Add('#Measurement %d', '#Ölçüm %d');
  Add('Green: decreased. Orange: increased. Changes below 5% are not colored.', 'Yeşil: azaldı. Turuncu: arttı. %5''ten küçük farklar renklendirilmez.');
  Add('Measurements', 'Ölçümler');
  Add('#End time', '#Bitiş');
  Add('CPU and memory', 'CPU ve bellek');
  Add('Errors', 'Hatalar');
  Add('#Last', '#Son');
  Add('Message', 'Mesaj');
  Add('Call stack', 'Çağrı yığını');
  Add('Growing classes in memory', 'Bellekte artan sınıflar');
  Add('counts taken', 'sayım yapıldı');
  Add('Class', 'Sınıf');
  Add('Unit', 'Birim');
  Add('#Instances', '#Adet');
  Add('Counts', 'Sayımlar');
  Add('Orange: grew in each of the last three counts.', 'Turuncu: son üç sayımın her birinde arttı.');
  Add('Classes in memory', 'Bellekteki sınıflar');
  Add('largest classes listed', 'en çok yer kaplayan sınıf listede');
  Add('HTTP requests', 'HTTP istekleri');
  Add('SQL queries', 'SQL sorguları');
  Add('The panel keeps at most the last %d requests and %0:d queries.', 'Panel en çok son %d isteği ve %0:d sorguyu tutar.');
  Add('ERROR', 'HATA');
  Add('   Duration: ', '   Süre: ');
  Add('Error: ', 'Hata: ');
  Add('--- Request ---', '--- İstek ---');
  Add('--- Response ---', '--- Yanıt ---');
  Add('   Response: ', '   Yanıt: ');
  Add('Request', 'İstek');
  Add('Response', 'Yanıt');
  Add('Tree view', 'Ağaç görünümü');
  Add(' · data channel is in another IDE',
    ' · veri kanalı başka IDE''de');
  Add('Another Delphi window owns the shared data channel. Records of the program this window debugs still arrive here if it was built with the current agent; older agents and programs that are not debugged go to the other window.',
    'Ortak veri kanalı başka bir Delphi penceresinde. Bu pencerenin debug ettiği program güncel ajanla derlendiyse kayıtları yine buraya gelir; eski ajanlar ve debug edilmeyen programlar öteki pencereye gider.');
  Add('Select a request to see its details', 'Ayrıntısı için bir istek seçin');
  Add('Find in details',
    'Ayrıntıda ara');
  Add('Searches the request and response; Enter: next, Shift+Enter: previous, Esc: clear',
    'İstek ve yanıtta arar; Enter: sonraki, Shift+Enter: önceki, Esc: temizle');
  Add('Copies the selected request as a cURL command (bash). Hidden values stay as ***',
    'Seçili isteği cURL komutu olarak kopyalar (bash). Gizli değerler *** olarak kalır');
  Add('Copied',
    'Kopyalandı');
  Add('Copy as cURL',
    'cURL olarak kopyala');
  Add('Copy URL',
    'Adresi kopyala');
  Add('Copy response',
    'Yanıtı kopyala');
  Add('Compare with previous response', 'Önceki yanıtla karşılaştır');
  Add('Request and response are identical', 'İstek ve yanıt aynı');
  Add('%d differences', '%d fark');
  Add('old', 'eski');
  Add('new', 'yeni');
  Add('Compared: ', 'Karşılaştırılan: ');
  Add('Address', 'Adres');
  Add('Copy row',
    'Satırı kopyala');
  Add('Copy value',
    'Değeri kopyala');
  Add('Copy as JSON',
    'JSON olarak kopyala');
  Add('Expand all',
    'Tümünü aç');
  Add('Collapse all',
    'Tümünü kapat');
  Add('Shows the request and response as collapsible nodes; right-click a row to copy it or its JSON',
    'İstek ve yanıtı açılıp kapanan düğümlerle gösterir; kopyalamak için satıra sağ tıklayın');
  Add('... (truncated)', '... (kırpıldı)');
  Add('first %s (truncated)', 'ilk %s (kırpıldı)');
  Add('... (truncated, %.0n characters in all)', '... (kırpıldı, tamamı %.0n karakter)');
  Add('first %s (truncated, %.0n characters in all)', 'ilk %s (kırpıldı, tamamı %.0n karakter)');
  Add('at least %d entries', 'en az %d kayıt');
  Add('Cookie', 'Çerez');
  Add('Parameter', 'Parametre');
  Add('URL segment', 'URL parçası');
  Add('Header', 'Başlık');
  Add('Body', 'Gövde');
  Add('File', 'Dosya');
  Add('SQL error: ', 'SQL hatası: ');
  Add(' ms   Rows: ', ' ms   Satır: ');
  Add('Ran ', 'Art arda ');
  Add(' times in a row; the query may be inside a loop.', '. kez çalıştı; döngü içinde sorgu olabilir.');
  Add('--- Parameters ---', '--- Parametreler ---');
  Add('Not responding (%.1f s): %s', 'Yanıt vermiyor (%.1f sn): %s');
  Add('; meanwhile %d HTTP requests, longest %d ms: %s', '; o sırada %d HTTP isteği, en uzunu %d ms: %s');
  Add('; %d queries, longest %d ms: %s', '; %d sorgu, en uzunu %d ms: %s');
  Add('%s; most time at line %s (%d%%) %s', '%s; en çok %s satırında (%%%d) %s');
  Add('Orange dot: HTTP request of %d ms or more, query of %d ms or more, or a query run %d times in a row'#13#10, 'Turuncu nokta: %d ms ve üstü HTTP isteği, %d ms ve üstü sorgu veya art arda %d kez çalışan sorgu'#13#10);
  Add('Red dot: failed HTTP request, failed query or an exception Delphi stopped on'#13#10, 'Kırmızı nokta: hatalı HTTP isteği, hatalı sorgu veya Delphi''nin durduğu exception'#13#10);
  Add('Red band: the program did not respond for more than %d ms'#13#10, 'Kırmızı şerit: program %d ms''den uzun yanıt vermedi'#13#10);
  Add('Orange line: start of a measurement, dashed: its end (measurement number on top)'#13#10, 'Turuncu çizgi: ölçüm başlangıcı, kesikliyse bitişi (üstünde ölçüm numarası)'#13#10);
  Add('Red GDI/USER count: close to the Windows limit of 10000'#13#10, 'Kırmızı GDI/USER sayısı: 10000 olan Windows sınırına yaklaşıldı'#13#10);
  Add('In the lists an orange row is slow, repeated or a freeze; a red row is an error', 'Listelerde turuncu satır yavaş, tekrarlayan veya donma; kırmızı satır hata');
  Add('Errors (%d)', 'Hatalar (%d)');
  Add('Times: %d   Thread: %u', 'Kez: %d   Thread: %u');
  Add('--- Call stack ---', '--- Çağrı yığını ---');
  Add('Fills when you start debugging (F9)', 'Debug başlatınca (F9) dolar');
  Add('avg %s   peak %s', 'ort %s   tepe %s');
  Add('-%d min', '-%d dk');
  Add('   freeze', '   donma');
  Add('Slow / repeated', 'Yavaş / tekrar');
  Add('Measurement', 'Ölçüm');
  Add('%d requests, %d ms', '%d istek, %d ms');
  Add(', all one after another', ', hepsi sırayla');
  Add(', at most %d at the same time', ', aynı anda en çok %d');
  Add(', in %d steps, at most %d at the same time', ', %d adımda, aynı anda en çok %d');
  Add(', longest %d ms', ', en uzunu %d ms');
  Add('Fills as HTTP requests arrive', 'HTTP istekleri geldikçe dolar');
  Add(' s', ' sn');
  Add('%s   %d ms   start %s (+%d ms)', '%s   %d ms   başlangıç %s (+%d ms)');
  Add('(arrays, records and other blocks)', '(dizi, kayıt ve diğer bloklar)');
  Add('(large blocks)', '(büyük bloklar)');
  Add('Could not open the program: ', 'Program açılamadı: ');
  Add('The 32-bit IDE cannot read the memory of a 64-bit program; use the 64-bit IDE.', '32 bit Delphi, 64 bit programın belleğini okuyamaz; 64 bit Delphi kullanın.');
  Add('Delphi''s memory manager was not found; the program may use a different memory manager.', 'Delphi''nin bellek yöneticisi bulunamadı; program başka bir bellek yöneticisi kullanıyor olabilir.');
  Add('Could not read the program''s memory; the program may have closed.', 'Programın belleği okunamadı; program kapanmış olabilir.');
  Add('(main program)', '(ana program)');
  Add('(outside own code)', '(kendi kodun dışında)');
  Add('Finding lines…', 'Satırlar bulunuyor…');
  Add('Profile the measurement',
    'Ölçümde profil al');
  Add('Sample the other threads too',
    'Diğer iş parçacıklarını da ölç');
  Add('Sampling interval: 2 ms (detailed, slows the program a little)',
    'Örnekleme aralığı: 2 ms (ayrıntılı, programı biraz yavaşlatır)');
  Add('Sampling interval: 5 ms',
    'Örnekleme aralığı: 5 ms');
  Add('Sampling interval: 10 ms (recommended)',
    'Örnekleme aralığı: 10 ms (önerilen)');
  Add('Sampling interval: 20 ms (long measurement)',
    'Örnekleme aralığı: 20 ms (uzun ölçüm)');
  Add('The heaviest call chain below the selected row outside your own code (outermost first). Double-click opens the source',
    'Seçili satırın altında, kendi kodun dışında en çok süre geçen çağrı zinciri (dıştan içe). Çift tıklayınca kaynağı açılır');
  Add('Main thread',
    'Ana iş parçacığı');
  Add('Thread %d%s — ran for %.0n ms',
    'İş parçacığı %d%s — %.0n ms çalıştı');
  Add('Difference from measurement %d (main thread)',
    'Ölçüm %d ile fark (ana iş parçacığı)');
  Add('Call chains outside your own code',
    'Kendi kodun dışındaki çağrı zincirleri');
  Add('Each table is the heaviest chain of the time spent below one line outside your own code: the outermost call on top, the place the time went into at the bottom.',
    'Her tablo, bir satırın altında kendi kodun dışında geçen sürenin en ağır zinciridir: en dıştaki halka üstte, zamanın geçtiği yer altta.');
  Add('Call', 'Halka');
  Add('Thread %d', 'İş parçacığı %d');
  Add('Seen running for %.0n ms, %.0n ms of processor time in all. The time it waited is not in the tree.',
    '%.0n ms çalışırken görüldü, toplam işlemci %.0n ms. Beklediği süre ağaçta yoktur.');
  Add('Profile difference', 'Profil farkı');
  Add('Main thread, busy time %.0n → %.0n ms. Each line is the time including what it calls; differences below 10 ms are left out.',
    'Ana iş parçacığı, iş süresi %.0n → %.0n ms. Her satır, çağırdıklarıyla birlikte geçen süredir; 10 ms''den küçük farklar yazılmaz.');
  Add('Below', 'Altında');
  Add('#Change (ms)', '#Fark (ms)');
  Add('Diff (ms)',
    'Fark (ms)');
  Add('Measurement %d → %d: busy %.0n → %.0n ms. Each row is the time including its callees.',
    'Ölçüm %d → %d: iş %.0n → %.0n ms. Her satır, çağırdıklarıyla birlikte geçen süredir.');
  Add('Measurement %d, thread %d: seen running for %.0n ms, total processor time %.0n ms. Time it spent waiting is not in the tree.',
    'Ölçüm %d, iş parçacığı %d: %.0n ms çalışırken görüldü, toplam işlemci %.0n ms. Beklediği süre ağaçta yoktur.');
  Add('%d%%', '%%%d');
  Add('The panel is locked until this finishes; a new measurement cannot start.',
    'Bitene kadar panel kilitli; yeni ölçüm başlatılamaz.');
  Add('Duration (s)', 'Süre (sn)');
  Add('Memory growth (MB)', 'Bellek artışı (MB)');
  Add('WS growth (MB)', 'WS artışı (MB)');
  Add('Handle growth', 'Handle artışı');
  Add('GDI growth', 'GDI artışı');
  Add('USER growth', 'USER artışı');
  Add('Thread growth', 'Thread artışı');
  Add('HTTP total (ms)', 'HTTP toplamı (ms)');
  Add('SQL total (ms)', 'SQL toplamı (ms)');
  Add('Freeze total (s)', 'Donma toplamı (sn)');
  Add('Average CPU (%)', 'Ortalama CPU (%)');
  Add('Peak memory (MB)', 'Tepe bellek (MB)');
  Add('Breakpoint added', 'Breakpoint eklendi');
  Add('Breakpoint deleted', 'Breakpoint silindi');
  Add('%d d %d h', '%d gün %d sa');
  Add('%d h %d min', '%d sa %d dk');
  Add('%s, build %d.%s, %s', '%s, derleme %d.%s, %s');
  Add('Diagnostics for the process being debugged: CPU, memory, freezes, HTTP, SQL, object counts and profiling', 'Hata ayıklanan programın tanılama paneli: CPU, bellek, donma, HTTP, SQL, nesne sayımı ve profil');
  Add('Measurement start', 'Ölçüm başlangıcı');
  Add('Measurement end', 'Ölçüm bitişi');
  Add('%s: %s, %d ms, start +%d ms', '%s: %s, %d ms, başlangıç +%d ms');
  Add('Diagnostic report', 'Tanılama raporu');
  Add('%s, average %.1f %s', '%s, ortalama %.1f %s');
  Add('Starts a measurement; the second click writes the difference to the Measurements tab', 'Ölçüme başlar, ikinci basışta aradaki farkı Ölçümler sekmesine yazar');
  Add('Clear the lists and graphs', 'Listeleri ve grafikleri temizle');
  Add('Writes the panel data to an HTML file', 'Paneldeki kayıtları HTML dosyasına yazar');
  Add('Search the list', 'Listede ara');
  Add('A freeze is counted when the program does not respond for longer than this', 'Program bu süreden uzun yanıt vermezse donma sayılır');
  Add('Slow: %d ms', 'Yavaş: %d ms');
  Add('Slow: %d s', 'Yavaş: %d sn');
  Add('Requests or queries that take this long or longer count as slow; the marks in the lists, graphs and report follow it', 'Bu süre ve üstü yavaş sayılır; liste, grafik ve rapordaki işaretler buna göre konur');
  Add('Freeze: 1 s', 'Donma: 1 sn');
  Add('Freeze: 250 ms', 'Donma: 250 ms');
  Add('Freeze: 500 ms', 'Donma: 500 ms');
  Add('Time', 'Zaman');
  Add('Lines running during the freeze; double-click to open the code', 'Donma sırasında çalışan satırlar; çift tıklayınca kod açılır');
  Add('Duration (ms)', 'Süre (ms)');
  Add('Rows', 'Satır');
  Add('Repeats', 'Tekrar');
  Add('Last', 'Son');
  Add('Count', 'Sayı');
  Add('Counts the objects in memory by class; the program keeps running', 'Bellekteki nesneleri sınıfına göre sayar; program durmaz');
  Add('Deletes the counts and starts over', 'Sayımları siler, baştan başlar');
  Add('Reset', 'Sıfırla');
  Add('Who holds it?', 'Kim tutuyor?');
  Add('Searching...', 'Aranıyor...');
  Add('Finds which classes hold the objects of the selected class; the program keeps running', 'Seçili sınıfın nesnelerini hangi sınıfların tuttuğunu arar; program durmaz');
  Add('The search is an estimate: a pointer that was released but not overwritten also looks like a hold. Double-click a class to open its code', 'Tarama tahminidir: bırakılmış ama üzerine yazılmamış bir işaretçi de tutma gibi görünür. Sınıfa çift tıklayınca kod açılır');
  Add('Held by', 'Tutan sınıf');
  Add('How', 'Nasıl');
  Add('Holder objects', 'Tutan nesne');
  Add('Holds', 'Tuttuğu');
  Add('field', 'alan');
  Add('interface', 'arayüz');
  Add('list / array', 'liste / dizi');
  Add('%s: %.0n objects.', '%s: %.0n nesne.');
  Add(' No objects left.', ' Nesne kalmamış.');
  Add(' A holder was found for all of them.', ' Hepsini tutan bulundu.');
  Add(' No holder was found for %.0n objects: leaked, or only in a local variable.', ' %.0n nesneyi tutan bulunamadı: sızmış ya da yalnızca yerel bir değişkende.');
  Add(' Part of the memory could not be read; the list may be incomplete.', ' Belleğin bir kısmı okunamadı, liste eksik olabilir.');
  Add(' (mutual)', ' (karşılıklı)');
  Add('Holders of %s objects', '%s nesnelerini tutanlar');
  Add(' The last %d rows are mutual: the object points to them too; most are its own parts and do not keep it alive.', ' Sondaki %d satır karşılıklı: nesne de onları gösteriyor; çoğu kendi parçasıdır, onu yaşatmaz.');
  Add('Show the graphs', 'Grafikleri göster');
  Add('Hides the graphs to make room for the lists', 'Grafikleri gizler; listelere yer açılır');
  Add('Who creates it?', 'Kim oluşturuyor?');
  Add('Show creators', 'Oluşturanları göster');
  Add('Watches the objects of the selected class created from now on; the second press shows which lines created the ones still alive. The program must be built with the DiagAgent.Alloc unit', 'Seçili sınıfın bundan sonra oluşturulan nesnelerini izler; ikinci basışta yaşayanları hangi satırların oluşturduğunu gösterir. Program DiagAgent.Alloc birimiyle derlenmiş olmalı');
  Add('Only objects created after the watch started that are still alive. Double-click a row to open the code', 'Yalnız izleme başladıktan sonra oluşturulup hâlâ yaşayan nesneler. Satıra çift tıklayınca kod açılır');
  Add('Created at', 'Oluşturan satır');
  Add('Objects', 'Nesne');
  Add('#Objects', '#Nesne');
  Add('Callers', 'Çağıranlar');
  Add('The program is not built with the DiagAgent.Alloc unit. Add the unit to the uses list of the project and rebuild.', 'Program DiagAgent.Alloc birimiyle derlenmemiş. Birimi projenin uses listesine ekleyip yeniden derleyin.');
  Add(': the instance size of the class could not be read.', ': sınıfın nesne boyu okunamadı.');
  Add('The program ended; the watch is over.', 'Program kapandı; izleme bitti.');
  Add('Watching %s. Do the operation you suspect in the program, then press "Show creators".', '%s izleniyor. Şüphelendiğiniz işlemi programda yapın, sonra "Oluşturanları göster"e basın.');
  Add('%s: %.0n objects created since the watch started are still alive.', '%s: izleme başladıktan sonra oluşturulup hâlâ yaşayan %.0n nesne.');
  Add(' %.0n of them have no line of the program in their stack.', ' %.0n tanesinin yığınında programın kendi satırı yok.');
  Add(' %.0n allocations could not be recorded (area full).', ' %.0n ayırma kaydedilemedi (alan dolu).');
  Add(' The watch is over.', ' İzleme bitti.');
  Add('Creators of %s objects', '%s nesnelerini oluşturanlar');
  Add('Profile of measurement %d: %.0n ms busy, %.0n ms idle, CPU %d%%.', 'Ölçüm %d profili: %.0n ms iş, %.0n ms boşta, CPU %%%d.');
  Add(' Finding the lines…', ' Satırlar bulunuyor…');
  Add(' %.0n ms stopped in the debugger is not counted.', ' Debugger''da durduğu %.0n ms sayılmadı.');
  Add(' The main thread could not be read.', ' Ana iş parçacığı okunamadı.');
  Add(' The program was idle during the measurement.', ' Program ölçüm boyunca boştaydı.');
  Add(' No source line of the program itself was found.', ' Programın kendi kaynak satırı bulunamadı.');
  Add(' The sample limit was reached; the rest was not counted.', ' Örnek sınırı doldu; sonrası sayılmadı.');
  Add('Measurement %d: lines that took the most time', 'Ölçüm %d: en çok süre alan satırlar');
  Add('Time spent on the main thread during the measurement, line by line. CPU: the share of that time it was running; low means the line was waiting. Double-click opens the code', 'Ölçüm sırasında ana iş parçacığında geçen süre, satır satır. CPU: sürenin ne kadarında çalıştığı; düşükse satır bir şeyi bekliyordur. Çift tıklayınca kod açılır');
  Add('(another array or record block)', '(başka bir dizi veya kayıt bloğu)');
  Add('(global variable)', '(global değişken)');
  Add('(array that nothing holds; may be a local variable)', '(tutanı bulunamayan dizi; yerel değişken olabilir)');
  Add('Class not found; the program may have restarted.', 'Sınıf bulunamadı; program yeniden başlamış olabilir.');
  Add('Orange: grew in each of the last three counts. Click a header to sort, double-click a class to open the code', 'Turuncu: son üç sayımın her birinde arttı. Başlığa tıklayınca sıralar, sınıfa çift tıklayınca kod açılır');
  Add('Instances', 'Adet');
  Add('Last change', 'Son fark');
  Add('First change', 'İlk fark');
  Add('KB change', 'KB farkı');
  Add('Duration', 'Süre');
  Add('Memory (MB)', 'Bellek (MB)');
  Add('Freeze (s)', 'Donma (sn)');
  Add('Avg. CPU (%)', 'Ort. CPU (%)');
  Add('Peak (MB)', 'Tepe (MB)');
  Add('Select two measurements with Ctrl to compare them', 'Karşılaştırmak için Ctrl ile iki ölçüm seçin');
  Add('Before', 'Önce');
  Add('After', 'Sonra');
  Add('Change', 'Fark');
  Add('HTML file (*.html)|*.html', 'HTML dosyası (*.html)|*.html');
  Add('Save report', 'Raporu kaydet');
  Add('%d failed', '%d hatalı');
  Add('%d entries', '%d kayıt');
  Add('%d%% busy', '%%%d işlem');
  Add('%d%% waiting', '%%%d bekleme');
  Add(' (CPU %d%%)', ' (CPU %%%d)');
  Add('%d%%', '%%%d');
  Add(', %d%%', ', %%%d');
  Add('Light / dark theme', 'Açık / koyu tema');
  Add('Memory (RAM)', 'Bellek (RAM)');
end;

initialization
  GTable := TDictionary<string, string>.Create;
  BuildTable;
  ResolveLanguage;

finalization
  FreeAndNil(GTable);

end.
