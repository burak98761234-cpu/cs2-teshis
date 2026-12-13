# CS2 Çökme Teşhis Aracı
# Sadece okur, sistemde hiçbir ayarı değiştirmez.
# Kullanım: CS2_Teshis.bat dosyasına çift tıkla.
param(
  [ValidateSet('menu', 'rapor', 'izle', 'duzelt', 'tektus')][string]$Mod = 'menu',
  [int]$Gun = 30,
  [switch]$Acma,
  [switch]$Deneme   # düzeltmede hiçbir şeyi değiştirmez, her soruya H der (test için)
)

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$Surum = '1.0'
$Cikti = Join-Path ([Environment]::GetFolderPath('Desktop')) 'CS2_Teshis'
[void](New-Item -ItemType Directory -Force -Path $Cikti)
$Admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$Bas = (Get-Date).AddDays(-$Gun)
$Otomatik = $false; $Yapilanlar = New-Object System.Collections.ArrayList; $ElleListe = @(); $YenidenBaslat = $false; $SteamKapatildi = $false

# ---------- yardımcılar ----------
function HtmlKac([object]$s) { [System.Net.WebUtility]::HtmlEncode([string]$s) }
function TZ($t) { if ($t) { ([datetime]$t).ToString('dd.MM.yyyy HH:mm') } else { '-' } }

function Olaylar([hashtable]$f, [datetime]$baslangic = $Bas) {
  $f.StartTime = $baslangic
  @(Get-WinEvent -FilterHashtable $f -ErrorAction SilentlyContinue)
}

# Olay verisini hem isimle hem sırayla (p0, p1...) okunur hale getirir
function Veri($e) {
  $h = @{}
  try {
    $x = [xml]$e.ToXml()
    $ns = New-Object Xml.XmlNamespaceManager $x.NameTable
    $ns.AddNamespace('e', 'http://schemas.microsoft.com/win/2004/08/events/event')
    $i = 0
    foreach ($d in $x.SelectNodes('//e:EventData/e:Data', $ns)) {
      $n = $d.GetAttribute('Name'); $t = $d.InnerText
      if ($n) { $h[$n] = $t }
      $h["p$i"] = $t; $i++
    }
  } catch {}
  $h
}
function Al($h, $isim, $sira) { if ($h.ContainsKey($isim) -and $h[$isim]) { $h[$isim] } else { $h["p$sira"] } }

function Kod([string]$s) {
  # '0x00000124' ya da '292' -> '0x124'
  try {
    if ($s -match '0x([0-9a-fA-F]+)') { return ('0x{0:x}' -f [Convert]::ToInt64($Matches[1], 16)) }
    if ($s -match '^\d+$') { return ('0x{0:x}' -f [int64]$s) }
  } catch {}
  $s
}

$Bulgular = New-Object System.Collections.ArrayList
function Ekle([int]$seviye, [string]$baslik, [string]$detay, [string]$oneri) {
  [void]$Bulgular.Add([pscustomobject]@{ S = $seviye; Baslik = $baslik; Detay = $detay; Oneri = $oneri })
}
$Zaman = New-Object System.Collections.ArrayList
function Z($t, [string]$tur, [string]$acik) { [void]$Zaman.Add([pscustomobject]@{ T = $t; Tur = $tur; Acik = $acik }) }

# ---------- bilgi tabloları ----------
$BSOD = @{
  '0x124' = 'WHEA_UNCORRECTABLE_ERROR: donanım hatası (CPU/RAM voltajı, EXPO/XMP/PBO/overclock, ısı, PSU)'
  '0x116' = 'VIDEO_TDR_FAILURE: ekran kartı yanıt vermedi (sürücü, GPU overclock, PSU)'
  '0x117' = 'VIDEO_TDR_TIMEOUT_DETECTED: ekran kartı zaman aşımı'
  '0x1a'  = 'MEMORY_MANAGEMENT: RAM hatası olasılığı yüksek (EXPO/XMP kapat, RAM testi)'
  '0x50'  = 'PAGE_FAULT_IN_NONPAGED_AREA: RAM ya da sürücü hatası'
  '0x3b'  = 'SYSTEM_SERVICE_EXCEPTION: sürücü (çoğu zaman GPU/antivirüs) ya da RAM'
  '0xa'   = 'IRQL_NOT_LESS_OR_EQUAL: sürücü ya da RAM'
  '0xd1'  = 'DRIVER_IRQL_NOT_LESS_OR_EQUAL: hatalı sürücü (ağ/ses/USB/GPU) ya da RAM'
  '0x133' = 'DPC_WATCHDOG_VIOLATION: sürücü takıldı (SSD firmware, SATA/NVMe, GPU sürücüsü)'
  '0x139' = 'KERNEL_SECURITY_CHECK_FAILURE: sürücü ya da RAM bozukluğu'
  '0x7e'  = 'SYSTEM_THREAD_EXCEPTION_NOT_HANDLED: sürücü hatası'
  '0x1000007e' = 'SYSTEM_THREAD_EXCEPTION_NOT_HANDLED: sürücü hatası'
  '0x1e'  = 'KMODE_EXCEPTION_NOT_HANDLED: sürücü ya da RAM'
  '0x1000008e' = 'KERNEL_MODE_EXCEPTION_NOT_HANDLED: sürücü ya da RAM'
  '0xef'  = 'CRITICAL_PROCESS_DIED: sistem dosyası/disk sorunu (sfc /scannow, disk kontrolü)'
  '0x9f'  = 'DRIVER_POWER_STATE_FAILURE: güç yönetimi/sürücü'
  '0x101' = 'CLOCK_WATCHDOG_TIMEOUT: CPU kararsız (overclock/undervolt/Curve Optimizer, BIOS)'
  '0x7f'  = 'UNEXPECTED_KERNEL_MODE_TRAP: donanım (RAM/CPU/overclock)'
  '0x19'  = 'BAD_POOL_HEADER: sürücü ya da RAM'
  '0xc2'  = 'BAD_POOL_CALLER: sürücü'
  '0x109' = 'CRITICAL_STRUCTURE_CORRUPTION: RAM ya da sürücü'
}

# İlk eşleşen kazanır
$Moduller = [ordered]@{
  'nvwgf2um|nvd3dum|nvoglv|nvlddmkm|nvgpucomp|nvapi|nvwgf2' = 'NVIDIA sürücüsü: DDU ile temiz sürücü kurulumu yap, GPU overclock''unu kapat'
  'amdxx|atidxx|amdxc|atiumd|amdvlk|atio6axx|amdihk|amdenc|amdxn' = 'AMD sürücüsü: DDU ile temiz kurulum; Adrenalin''de Anti-Lag, Radeon Boost, Chill, overclock/undervolt kapat'
  'igd1|igdumd|igxe|igc64|intelocl' = 'Intel ekran sürücüsü: oyun yanlış (dahili) GPU''da çalışıyor olabilir'
  'GameOverlayRenderer' = 'Steam overlay: Steam > Ayarlar > Oyun İçi > overlay''i kapat'
  'RTSS|RTSSHooks' = 'RivaTuner / MSI Afterburner overlay: kapatıp test et'
  'Discord' = 'Discord overlay: Discord ayarlarından kapat'
  'n_overlay|faceit' = 'FACEIT/üçüncü parti overlay: kapat, başlatma seçeneklerinden -allow_third_party_software sil'
  'overwolf|owclient' = 'Overwolf: kapat/kaldır'
  'medal' = 'Medal overlay: kapat'
  'nahimic|sonic|a-volute|audiodevprops' = 'Nahimic / Sonic Studio ses yazılımı: oyunlarda bilinen çökme nedeni, servisini kapat ya da kaldır'
  'steamclient' = 'Steam istemci dosyası: Steam''i onar ya da yeniden kur'
  '^(tier0|engine2|client|server|materialsystem2|scenesystem|schemasystem|panorama|panoramauiclient|networksystem|filesystem_stdio|soundsystem|worldrenderer|resourcesystem|animationsystem|inputsystem|matchmaking)\.dll$' = 'CS2''nin kendi dosyası: Steam''de dosya bütünlüğünü doğrula; sürekli tekrarlıyorsa RAM/CPU kararsızlığı (EXPO/XMP, PBO kapatıp test)'
  'rendersystem|d3d11|dxgi|d3d12|vulkan' = 'Grafik katmanı: GPU sürücüsünü temiz kur, -vulkan varsa sil, GPU overclock kapat'
  'ntdll|kernelbase|ucrtbase|msvcp|vcruntime' = 'Windows çekirdeği/çalışma zamanı: RAM/overclock kararsızlığı ya da bozuk sistem dosyası (sfc /scannow, VC++ yeniden kur)'
  '^$|unknown' = 'Bilinmeyen modül: çoğu zaman bellek bozulması (RAM/overclock) ya da overlay/hile önleyici çakışması'
}
function ModulAcikla([string]$m) {
  foreach ($k in $Moduller.Keys) { if ($m -match $k) { return $Moduller[$k] } }
  'Üçüncü parti bir DLL: adını Google''da ara; overlay/RGB/ses yazılımıysa kapatıp test et'
}

$Istisnalar = @{
  'c0000005' = 'erişim ihlali (sürücü/overlay/RAM)'
  'c0000409' = 'fastfail (çoğu zaman overlay ya da sürücü)'
  'c0000374' = 'heap bozulması (RAM/overclock şüphesi)'
  'c000001d' = 'geçersiz CPU komutu: CPU kararsız (undervolt/Curve Optimizer/overclock)'
  'c0000096' = 'yetkisiz komut: CPU kararsızlığı'
  'e06d7363' = 'C++ istisnası'
  '80000003' = 'kesme noktası (oyun kendini kapattı)'
  'c00000fd' = 'stack overflow'
  'c0000006' = 'sayfa hatası: disk/sayfa dosyası okunamadı'
  'c0000142' = 'DLL başlatılamadı'
}

# ---------- RAPOR ----------
function Rapor {
  Write-Host ''
  Write-Host "Son $Gun gün inceleniyor, 20-60 sn sürebilir..." -ForegroundColor Cyan

  # --- Sistem bilgisi ---
  $os = Get-CimInstance Win32_OperatingSystem
  $cs = Get-CimInstance Win32_ComputerSystem
  $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
  $bb = Get-CimInstance Win32_BaseBoard | Select-Object -First 1
  $bios = Get-CimInstance Win32_BIOS | Select-Object -First 1
  $gpus = @(Get-CimInstance Win32_VideoController | Where-Object { $_.Name -notmatch 'Basic|Virtual|Parsec|Remote|Mirage|Meta|Citrix|Spacedesk|Idd' })
  $ramlar = @(Get-CimInstance Win32_PhysicalMemory)
  $ramGB = [math]::Round((($ramlar | Measure-Object Capacity -Sum).Sum) / 1GB)
  $ramHiz = ($ramlar | Measure-Object ConfiguredClockSpeed -Maximum).Maximum
  $ddr = switch ((@($ramlar)[0]).SMBIOSMemoryType) { 34 { 'DDR5' } 26 { 'DDR4' } 24 { 'DDR3' } default { 'DDR' } }
  $parcalar = @($ramlar | ForEach-Object { ([string]$_.PartNumber).Trim() } | Sort-Object -Unique)
  $sistemSurucu = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
  $bosGB = [math]::Round($sistemSurucu.FreeSpace / 1GB)
  $diskler = @(Get-PhysicalDisk)
  $pfOto = $cs.AutomaticManagedPagefile
  $pf = @(Get-CimInstance Win32_PageFileUsage)
  $pfMB = ($pf | Measure-Object AllocatedBaseSize -Sum).Sum
  $acilis = $os.LastBootUpTime

  $sis = [ordered]@{
    'Windows'        = "$($os.Caption) (build $($os.BuildNumber))"
    'İşlemci'        = ([string]$cpu.Name).Trim()
    'Anakart'        = "$($bb.Manufacturer) $($bb.Product)"
    'BIOS'           = "$($bios.SMBIOSBIOSVersion) - $(([datetime]$bios.ReleaseDate).ToString('dd.MM.yyyy'))"
    'RAM'            = "$ramGB GB $ddr, $($ramlar.Count) modül, çalışma hızı $ramHiz MT/s, model: $($parcalar -join ', ')"
    'Sayfa dosyası'  = $(if ($pfOto) { "Otomatik ($pfMB MB)" } elseif ($pf.Count) { "Elle ayarlı ($pfMB MB)" } else { 'KAPALI' })
    "Disk ($env:SystemDrive) boş" = "$bosGB GB"
    'Son açılış'     = TZ $acilis
  }
  $i = 1
  foreach ($g in $gpus) {
    $sis["Ekran kartı $i"] = "$($g.Name) - sürücü $($g.DriverVersion) ($(([datetime]$g.DriverDate).ToString('dd.MM.yyyy')))"
    $i++
  }
  foreach ($d in $diskler) {
    $sis["Disk: $($d.FriendlyName)"] = "$($d.MediaType), $([math]::Round($d.Size/1GB)) GB, sağlık: $($d.HealthStatus)"
  }

  # --- Ani kapanmalar (Kernel-Power 41) ---
  $kp = Olaylar @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41 }
  $aniKapanma = @(); $tusKapanma = @(); $kpBsod = @()
  foreach ($e in $kp) {
    $v = Veri $e
    $bc = [string]$v['BugcheckCode']; $pb = [string]$v['PowerButtonTimestamp']
    if ($bc -and $bc -ne '0') { $kpBsod += $e; Z $e.TimeCreated 'Mavi ekran sonrası açılış' ("Kod " + (Kod $bc)) }
    elseif ($pb -and $pb -ne '0') { $tusKapanma += $e; Z $e.TimeCreated 'Güç tuşuyla kapatma' 'Donma sonrası güç tuşuna basılı tutulmuş olabilir' }
    else { $aniKapanma += $e; Z $e.TimeCreated 'ANİ KAPANMA' 'Mavi ekran yok, elektrik kesilmiş gibi kapandı' }
  }

  # --- Mavi ekran kodları ---
  $bsodKodlari = @{}
  foreach ($e in (Olaylar @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001 })) {
    $v = Veri $e
    $k = Kod ("$($v['p0']) $($e.Message)")
    $bsodKodlari[$k] = 1 + [int]$bsodKodlari[$k]
    Z $e.TimeCreated 'MAVİ EKRAN' ("$k " + $BSOD[$k])
  }
  foreach ($e in $kpBsod) {
    $k = Kod ([string](Veri $e)['BugcheckCode'])
    if (-not $bsodKodlari.ContainsKey($k)) { $bsodKodlari[$k] = 1 }
  }

  # --- WHEA donanım hataları ---
  $whea = Olaylar @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger' }
  foreach ($e in $whea) { Z $e.TimeCreated 'DONANIM HATASI (WHEA)' ((([string]$e.Message) -split "`n")[0]) }

  # --- Ekran kartı sürücüsü çökmeleri ---
  $tdr = @()
  foreach ($p in 'Display', 'nvlddmkm', 'amdkmdag', 'amdwddmg') {
    $tdr += Olaylar @{ LogName = 'System'; ProviderName = $p; Level = 1, 2, 3 }
  }
  foreach ($e in $tdr) { Z $e.TimeCreated 'Ekran kartı sürücüsü' ("$($e.ProviderName) #$($e.Id): " + ((([string]$e.Message) -split "`n")[0])) }
  $lke = @()
  foreach ($e in (Olaylar @{ LogName = 'Application'; ProviderName = 'Windows Error Reporting'; Id = 1001 })) {
    $v = Veri $e
    if ($v['p2'] -eq 'LiveKernelEvent') {
      $lke += $e
      $c = [string]$v['p5']
      $a = if ($c -match '^(141|117|1a8|193)$') { 'ekran kartı donması/kurtarma' } else { 'çekirdek olayı' }
      Z $e.TimeCreated 'LiveKernelEvent' "Kod $c ($a)"
    }
  }
  $gpuDonma = @($lke | Where-Object { (Veri $_)['p5'] -match '^(141|117)$' }).Count + @($tdr | Where-Object { $_.Id -eq 4101 -or $_.ProviderName -ne 'Display' }).Count

  # --- Uygulama çökmeleri ---
  $cokmeler = foreach ($e in (Olaylar @{ LogName = 'Application'; ProviderName = 'Application Error'; Id = 1000 })) {
    $v = Veri $e
    [pscustomobject]@{
      T   = $e.TimeCreated
      App = ([string](Al $v 'AppName' 0)).ToLower()
      Mod = [string](Al $v 'ModuleName' 3)
      Kod = (([string](Al $v 'ExceptionCode' 6)) -replace '^0x', '').ToLower()
    }
  }
  $cokmeler = @($cokmeler)
  $cs2 = @($cokmeler | Where-Object { $_.App -eq 'cs2.exe' })
  $steam = @($cokmeler | Where-Object { $_.App -match '^steam(service)?\.exe$' })
  $webhelper = @($cokmeler | Where-Object { $_.App -eq 'steamwebhelper.exe' })
  $diger = @($cokmeler | Where-Object { $_.App -notmatch '^(cs2|steam|steamwebhelper|steamservice)\.exe$' -and $_.App })
  $digerUyg = @($diger | ForEach-Object { $_.App } | Sort-Object -Unique)
  foreach ($c in ($cs2 + $steam)) {
    $x = $Istisnalar[$c.Kod]
    Z $c.T "$($c.App) çöktü" ("Modül: $($c.Mod), kod $($c.Kod)" + $(if ($x) { " - $x" } else { '' }))
  }
  $donma = @(Olaylar @{ LogName = 'Application'; ProviderName = 'Application Hang'; Id = 1002 } | Where-Object { (Veri $_)['p0'] -match '^cs2\.exe$' })
  foreach ($e in $donma) { Z $e.TimeCreated 'cs2.exe dondu' 'Yanıt vermedi, kapatıldı' }

  # --- Diğer sistem olayları ---
  $kaynak = Olaylar @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Resource-Exhaustion-Detector'; Id = 2004 }
  foreach ($e in $kaynak) { Z $e.TimeCreated 'BELLEK DOLDU' 'Windows sanal belleği tükendi, programları kapattı' }
  $diskOlay = @()
  $diskOlay += Olaylar @{ LogName = 'System'; ProviderName = 'disk'; Id = 7, 51, 153 }
  $diskOlay += Olaylar @{ LogName = 'System'; ProviderName = 'Ntfs'; Id = 55 }
  foreach ($e in $diskOlay) { Z $e.TimeCreated 'Disk hatası' ((([string]$e.Message) -split "`n")[0]) }
  $ramTest = Olaylar @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-MemoryDiagnostics-Results' } ((Get-Date).AddDays(-365)) | Select-Object -First 1

  # --- Dump dosyaları ---
  $minidump = @(Get-ChildItem "$env:SystemRoot\Minidump\*.dmp" | Sort-Object LastWriteTime -Descending)
  $lkr = @(Get-ChildItem "$env:SystemRoot\LiveKernelReports" -Recurse -Filter *.dmp | Where-Object { $_.LastWriteTime -gt $Bas } | Sort-Object LastWriteTime -Descending)

  # --- Steam / CS2 ---
  $steamYol = (Get-ItemProperty 'HKCU:\Software\Valve\Steam').SteamPath
  if (-not $steamYol) { $steamYol = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam').InstallPath }
  $steamYol = ([string]$steamYol) -replace '/', '\'
  $kutuphaneler = @($steamYol)
  $vdf = Get-Content -Raw -LiteralPath "$steamYol\steamapps\libraryfolders.vdf"
  foreach ($m in [regex]::Matches([string]$vdf, '"path"\s+"([^"]+)"')) { $kutuphaneler += ($m.Groups[1].Value -replace '\\\\', '\') }
  $cs2Yol = $kutuphaneler | Sort-Object -Unique | ForEach-Object { Join-Path $_ 'steamapps\common\Counter-Strike Global Offensive' } | Where-Object { Test-Path $_ } | Select-Object -First 1
  $cs2Dump = @()
  if ($cs2Yol) { $cs2Dump = @(Get-ChildItem (Join-Path $cs2Yol 'game\bin\win64') -Filter *.mdmp | Where-Object { $_.LastWriteTime -gt $Bas } | Sort-Object LastWriteTime -Descending) }
  $baslatma = $null
  $lc = Get-ChildItem "$steamYol\userdata\*\config\localconfig.vdf" | Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if ($lc) {
    $m = [regex]::Match((Get-Content -Raw -LiteralPath $lc.FullName), '"730"\s*\{(?:[^{}]|\{[^{}]*\})*?"LaunchOptions"\s+"((?:[^"\\]|\\.)*)"')
    if ($m.Success) { $baslatma = $m.Groups[1].Value -replace '\\"', '"' }
  }
  if ($baslatma) { $sis['CS2 başlatma seçenekleri'] = $baslatma }
  if ($cs2Yol) { $sis['CS2 klasörü'] = $cs2Yol }

  # --- Riskli yazılımlar ---
  $kurulu = @(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' | ForEach-Object { $_.DisplayName } | Where-Object { $_ })
  $calisan = @(Get-Process | ForEach-Object { $_.ProcessName })
  $riskTablo = [ordered]@{
    'MSI Afterburner|RivaTuner|^RTSS$|MSIAfterburner' = 'Overlay + GPU overclock'
    'Overwolf|Medal|Outplayed'                       = 'Oyun içi overlay'
    'Nahimic|Sonic Studio|A-Volute'                  = 'Ses yazılımı, oyunlarda bilinen çökme nedeni'
    'NZXT CAM|iCUE|Armoury Crate|ArmouryCrate|AURA|SignalRGB|RGB Fusion|Mystic Light|L-Connect|LightingService' = 'RGB/donanım izleme yazılımı'
    'Ryzen Master|ThrottleStop|Extreme Tuning|Precision X|Ryzen Controller' = 'Overclock/undervolt aracı'
    'Razer Cortex|Game Booster|Driver Booster|Advanced SystemCare|Wise Game' = 'Optimizasyon/sürücü güncelleyici'
    'Wallpaper Engine|^wallpaper(32|64)$|Lively'    = 'Canlı duvar kağıdı'
    'FACEIT'                                         = 'FACEIT istemcisi/overlay'
    'Riot Vanguard|^vgtray$'                         = 'Riot Vanguard (çekirdek hile önleyici)'
  }
  $riskli = @()
  foreach ($k in $riskTablo.Keys) {
    $bul = @($kurulu + $calisan | Where-Object { $_ -match $k } | Sort-Object -Unique)
    if ($bul.Count) { $riskli += "$($bul -join ', '): $($riskTablo[$k])" }
  }

  # --- Son izleme kaydı ---
  $izlemeOzet = $null
  $iz = Get-ChildItem (Join-Path $Cikti 'izleme_*.csv') | Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if ($iz) {
    $satirlar = @(Get-Content -LiteralPath $iz.FullName -Encoding UTF8 | Where-Object { $_ -and $_ -notmatch '^#' })
    $bitti = (Get-Content -LiteralPath $iz.FullName -Tail 1) -match '^#BITTI'
    $veri = @($satirlar | ConvertFrom-Csv -Delimiter ';')
    if ($veri.Count) {
      $son = $veri[-1]
      $sonZaman = [datetime]::ParseExact($son.Zaman, 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
      $maxGpu = ($veri | Where-Object { $_.GPU_Sicaklik -match '^\d+$' } | ForEach-Object { [int]$_.GPU_Sicaklik } | Measure-Object -Maximum).Maximum
      $maxAcpi = ($veri | Where-Object { $_.ACPI_Sicaklik -match '^\d+$' } | ForEach-Object { [int]$_.ACPI_Sicaklik } | Measure-Object -Maximum).Maximum
      $minRam = ($veri | Where-Object { $_.Bos_RAM_MB -match '^\d+$' } | ForEach-Object { [int]$_.Bos_RAM_MB } | Measure-Object -Minimum).Minimum
      $kapanisSonra = @($aniKapanma + $tusKapanma + $kpBsod | Where-Object { $_.TimeCreated -gt $sonZaman -and $_.TimeCreated -lt $sonZaman.AddHours(3) })
      $izlemeOzet = [pscustomobject]@{ Dosya = $iz.Name; Son = $sonZaman; Bitti = $bitti; MaxGpu = $maxGpu; MaxAcpi = $maxAcpi; MinRam = $minRam; Kapanma = $kapanisSonra.Count; Sonlar = @($veri | Select-Object -Last 8) }
    }
  }

  # ================= TEŞHİS =================
  $sorunVar = ($aniKapanma.Count + $whea.Count + $bsodKodlari.Count + $cs2.Count) -gt 0

  if ($aniKapanma.Count) {
    Ekle 3 "PC $($aniKapanma.Count) kez mavi ekran vermeden aniden kapandı" `
      ("Tarihler: " + (($aniKapanma | Select-Object -First 8 | ForEach-Object { TZ $_.TimeCreated }) -join ', ')) `
      "Elektrik kesilmiş gibi kapanma neredeyse her zaman donanımdır. Sırayla: 1) Güç kaynağı (PSU): watt ve kalite yeterli mi, ekran kartına AYRI kablolar mı gidiyor (tek kablo ikiye bölünmesin), uzatma/priz değiştir. 2) Sıcaklık: HWiNFO64 ile oyun sırasında CPU ve GPU sıcaklığına bak (IZLEME_BASLAT dosyası da kayıt tutar). 3) BIOS'ta EXPO/XMP, PBO ve tüm overclock/undervolt ayarlarını kapatıp 1-2 gün oyna. 4) BIOS'u güncelle."
  }
  if ($tusKapanma.Count) {
    Ekle 2 "PC $($tusKapanma.Count) kez güç tuşuyla kapatılmış" ("Tarihler: " + (($tusKapanma | Select-Object -First 8 | ForEach-Object { TZ $_.TimeCreated }) -join ', ')) `
      "Ekran donup güç tuşuna basılı tutulduysa bu kayıt oluşur. Donma; ekran kartı sürücüsü, RAM/overclock ya da ısınmadan olur."
  }
  foreach ($k in $bsodKodlari.Keys) {
    $acik = $BSOD[$k]; if (-not $acik) { $acik = 'Bu kodu internette ara (ör. "bugcheck ' + $k + '")' }
    Ekle 3 "Mavi ekran: $k ($($bsodKodlari[$k]) kez)" $acik "Minidump dosyaları gönderim klasörüne kopyalandı; WinDbg ya da BlueScreenView ile hangi sürücünün çöktüğü görülebilir."
  }
  if ($whea.Count) {
    $wid = ($whea | Group-Object Id | ForEach-Object { "#$($_.Name) x$($_.Count)" }) -join ', '
    Ekle 3 "Donanım hatası kaydı (WHEA): $($whea.Count) adet" "Olay kimlikleri: $wid. 18/1 = ölümcül CPU hatası, 19 = düzeltilmiş CPU önbellek hatası, 17 = PCIe hatası, 47 = düzeltilmiş RAM hatası." `
      "Donanım kararsız demektir. BIOS'ta EXPO/XMP, PBO/Curve Optimizer, CPU/GPU undervolt-overclock ayarlarını kapat (Load Optimized Defaults). BIOS'u güncelle. Devam ederse RAM'leri tek tek dene."
  }
  if ($gpuDonma -gt 0) {
    $s = if ($gpuDonma -ge 3) { 3 } else { 2 }
    Ekle $s "Ekran kartı sürücüsü $gpuDonma kez çöktü/kurtarıldı" "Windows ekran kartı sürücüsünü yeniden başlatmak zorunda kaldı (TDR)." `
      "DDU ile sürücüyü tamamen sil, güncel sürücüyü temiz kur. GPU overclock/undervolt kapat. PSU ve GPU güç kablolarını kontrol et. Ekran kartı sıcaklığına bak."
  }
  if ($cs2.Count) {
    $gm = $cs2 | Group-Object Mod | Sort-Object Count -Descending
    $det = ($gm | ForEach-Object { "$($_.Name) x$($_.Count)" }) -join ', '
    $kodlar = ($cs2 | Group-Object Kod | ForEach-Object { $x = $Istisnalar[$_.Name]; "$($_.Name) x$($_.Count)" + $(if ($x) { " ($x)" } else { '' }) }) -join ', '
    $one = ModulAcikla ($gm[0].Name)
    Ekle 2 "CS2 $($cs2.Count) kez çöktü" "Çöken modül: $det`nHata kodu: $kodlar" "En sık modül '$($gm[0].Name)' için: $one. Ek olarak: Steam'de CS2 > Özellikler > Yüklü Dosyalar > Dosya bütünlüğünü doğrula; tüm overlay'leri kapat."
  }
  if ($donma.Count) { Ekle 2 "CS2 $($donma.Count) kez donup yanıt vermedi" '' 'Genelde ekran kartı sürücüsü ya da disk/RAM darboğazı. GPU sürücüsünü temiz kur.' }
  if ($cs2.Count -and $steam.Count) {
    $birlikte = @($cs2 | Where-Object { $t = $_.T; @($steam | Where-Object { [math]::Abs(($_.T - $t).TotalSeconds) -lt 180 }).Count -gt 0 }).Count
    if ($birlikte) { Ekle 3 "CS2 ve Steam $birlikte kez aynı anda çöktü" 'İki ayrı program aynı anda düşüyor.' 'Oyun hatası değil, sistem seviyesi sorun: RAM/CPU kararsızlığı (EXPO/XMP, PBO kapat, RAM testi) ya da ikisine de giren bir overlay/yazılım.' }
  }
  if ($steam.Count) {
    $sm = ($steam | Group-Object Mod | ForEach-Object { "$($_.Name) x$($_.Count)" }) -join ', '
    Ekle 2 "Steam $($steam.Count) kez çöktü" "Modül: $sm" "Steam'i kapat, Steam klasöründeki 'appcache' klasörünü sil, Steam'i yönetici olarak değil normal aç. Steam Beta'daysan çık. Sürerse Steam'i onar."
  }
  if ($webhelper.Count -ge 5) { Ekle 1 "Steam tarayıcı bileşeni (steamwebhelper) $($webhelper.Count) kez çöktü" '' 'Steam > Ayarlar > Arayüz: "GPU hızlandırmalı görüntüleme" kapat. Genelde zararsızdır.' }
  if ($digerUyg.Count -ge 3) {
    Ekle 2 "Başka $($digerUyg.Count) farklı program da çöktü" ($digerUyg -join ', ') 'Birçok farklı program çöküyorsa sorun oyunda değil sistemde: RAM/overclock kararsızlığı, bozuk sistem dosyası (Yönetici CMD: sfc /scannow) ya da ortak bir yazılım (antivirüs, overlay).'
  }
  if ($kaynak.Count) { Ekle 3 "Bellek $($kaynak.Count) kez tükendi" 'Windows sanal belleği bitince programları kapatır; CS2 ve Steam aniden kapanır.' 'Sayfa dosyasını "Otomatik yönet" yap. Arka planda RAM yiyen programları (tarayıcı sekmeleri vb.) kapat.' }
  if (-not $pfOto -and -not $pf.Count) { Ekle 3 'Sayfa dosyası (pagefile) KAPALI' 'CS2 sayfa dosyası kapalıyken bellek dolunca çöker.' 'Sistem > Gelişmiş sistem ayarları > Performans > Gelişmiş > Sanal bellek: "Tüm sürücüler için ... otomatik yönet" işaretle, yeniden başlat.' }
  elseif (-not $pfOto -and $pfMB -lt 8000) { Ekle 2 "Sayfa dosyası küçük ($pfMB MB)" '' 'Sanal belleği "Otomatik yönet" yap.' }
  if ($ramGB -lt 16) { Ekle 2 "RAM az: $ramGB GB" 'CS2 için 16 GB önerilir.' 'Arka plan programlarını kapat; sayfa dosyası otomatik olsun.' }
  if ($parcalar.Count -gt 1) { Ekle 2 'Farklı model RAM''ler karışık takılı' ($parcalar -join ', ') 'Karışık RAM kararsızlık yapar. Tek tek ya da aynı model çiftle test et.' }
  $expo = ($ddr -eq 'DDR5' -and $ramHiz -gt 5600) -or ($ddr -eq 'DDR4' -and $ramHiz -gt 3200)
  if ($expo) {
    $s = if ($aniKapanma.Count -or $whea.Count -or $bsodKodlari.Count -or $digerUyg.Count -ge 3) { 2 } else { 1 }
    Ekle $s "RAM $ramHiz MT/s: EXPO/XMP açık" 'Hız profili RAM''i fabrika hızının üstünde çalıştırır; bazı işlemci/anakart ikilileri bunda kararsızdır.' 'Test için BIOS''ta EXPO/XMP''yi kapat, 1-2 gün oyna. Sorun biterse EXPO''yu açıp BIOS''u güncelle ya da bir kademe düşük hız dene.'
  }
  $biosTarih = [datetime]$bios.ReleaseDate
  if ($biosTarih -and $biosTarih -lt (Get-Date).AddMonths(-18)) {
    $am5 = ([string]$cpu.Name) -match 'Ryzen.*\b[79]\d{3}'
    $s = if ($am5 -and $biosTarih.Year -le 2023) { 3 } else { 2 }
    $ek = if ($s -eq 3) { ' Ryzen 7000/9000 (AM5) için 2023 BIOS''ları RAM/EXPO kararlılığı ve voltaj güvenliği açısından eski; mutlaka güncelle.' } else { '' }
    Ekle $s "BIOS eski: $($biosTarih.ToString('dd.MM.yyyy'))" "$($bb.Manufacturer) $($bb.Product), sürüm $($bios.SMBIOSBIOSVersion).$ek" 'Anakart üreticisinin sitesinden en güncel kararlı BIOS''u kur (USB ile, Q-Flash/EZ Flash/M-Flash). Güncellemede elektrik kesilmemeli.'
  }
  foreach ($g in $gpus) {
    $dt = [datetime]$g.DriverDate
    if ($dt -and $dt -lt (Get-Date).AddMonths(-9) -and $g.Name -match 'NVIDIA|AMD|Radeon|Arc') { Ekle 2 "Ekran kartı sürücüsü eski: $($dt.ToString('dd.MM.yyyy'))" $g.Name 'Güncel sürücüyü DDU ile temiz kur.' }
  }
  foreach ($d in $diskler) { if ($d.HealthStatus -and $d.HealthStatus -ne 'Healthy') { Ekle 3 "Disk sağlığı kötü: $($d.FriendlyName)" "Durum: $($d.HealthStatus)" 'Verileri yedekle, CrystalDiskInfo ile kontrol et, diski değiştir.' } }
  if ($diskOlay.Count) { Ekle 2 "Disk hatası kaydı: $($diskOlay.Count)" '' 'CrystalDiskInfo ile disk sağlığına bak; SATA kablosunu değiştir; NVMe ise firmware güncelle.' }
  if ($bosGB -lt 20) { Ekle 2 "Sistem diskinde az yer: $bosGB GB" '' 'En az 20-30 GB boş bırak (sayfa dosyası ve shader önbelleği için).' }
  if ($ramTest) {
    if ($ramTest.Id -eq 1202) { Ekle 3 'Windows RAM testi HATA buldu' (TZ $ramTest.TimeCreated) 'RAM arızalı ya da kararsız: EXPO/XMP kapat, modülleri tek tek test et.' }
    else { Ekle 0 'Windows RAM testi temiz' (TZ $ramTest.TimeCreated) '' }
  }
  if ($baslatma -match '-allow_third_party_software|-vulkan|-threads|-high|\+mat_|-tickrate|-noreflex') {
    Ekle 1 'Riskli CS2 başlatma seçenekleri var' $baslatma 'Test için başlatma seçeneklerini tamamen boşalt. -allow_third_party_software overlay''lerin oyuna girmesine izin verir; -vulkan ve -threads çökme yapabilir.'
  }
  if ($riskli.Count) { Ekle 1 'Çakışma yapabilecek yazılımlar' ($riskli -join "`n") 'Test için bunları kapat (görev yöneticisi > başlangıç) ve 1-2 gün oyna.' }
  if ($cs2Dump.Count) { Ekle 1 "CS2 çökme dökümü: $($cs2Dump.Count) adet" "Son: $($cs2Dump[0].Name) ($(TZ $cs2Dump[0].LastWriteTime))" 'Gerekirse uzman incelemesi için bu dosyalar kullanılabilir.' }
  if ($lkr.Count) { Ekle 2 "LiveKernelReports: $($lkr.Count) çekirdek raporu" (($lkr | Select-Object -First 5 | ForEach-Object { "$($_.Directory.Name)\$($_.Name)" }) -join "`n") 'WATCHDOG dosyaları ekran kartının takıldığını gösterir: GPU sürücüsü, overclock, PSU.' }
  if ($izlemeOzet) {
    $d = "Dosya: $($izlemeOzet.Dosya), son kayıt $(TZ $izlemeOzet.Son). En yüksek GPU sıcaklığı: $(if ($izlemeOzet.MaxGpu) { "$($izlemeOzet.MaxGpu) °C" } else { 'ölçülemedi (NVIDIA değil, HWiNFO64 kullan)' }), en yüksek ACPI sıcaklığı: $(if ($izlemeOzet.MaxAcpi) { "$($izlemeOzet.MaxAcpi) °C" } else { 'yok' }), en düşük boş RAM: $($izlemeOzet.MinRam) MB."
    if (-not $izlemeOzet.Bitti -and $izlemeOzet.Kapanma) { Ekle 3 'İzleme sırasında PC kapandı' $d 'Aşağıdaki "Kapanmadan önceki son değerler" tablosuna bak. Sıcaklık 90 °C üstündeyse soğutma; normalse güç kaynağı en büyük şüpheli.' }
    else { Ekle 1 'Son izleme kaydı' $d '' }
    if ($izlemeOzet.MaxGpu -ge 88) { Ekle 2 "Ekran kartı çok ısınıyor: $($izlemeOzet.MaxGpu) °C" '' 'Kasa hava akışı, toz temizliği, GPU fan eğrisi. Gerekirse termal macun/ped.' }
  }
  if (-not $Admin) { Ekle 1 'Yönetici olarak çalışmadı' 'Mavi ekran dökümleri okunamadı.' 'CS2_DUZELT dosyasına çift tıklayıp izin penceresinde Evet de.' }
  if (-not $sorunVar -and -not $tusKapanma.Count -and -not $steam.Count) {
    Ekle 0 "Son $Gun günde ani kapanma, mavi ekran ya da CS2 çökmesi kaydı yok" '' 'Sorun bu süreden eskiyse "-Gun 90" ile tekrar çalıştır, ya da sorun olunca hemen raporu yeniden oluştur.'
  }

  # ================= HTML =================
  $etiket = @{ 3 = @('KRİTİK', '#e5484d'); 2 = @('UYARI', '#f5a524'); 1 = @('BİLGİ', '#3e8ef7'); 0 = @('TEMİZ', '#30a46c') }
  $sb = New-Object Text.StringBuilder
  $css = 'body{font-family:Segoe UI,Arial,sans-serif;background:#0f1115;color:#e6e6e6;max-width:1000px;margin:24px auto;padding:0 16px;line-height:1.45}h1{font-size:24px;margin:0 0 4px}h2{font-size:18px;margin:30px 0 10px;border-bottom:1px solid #2a2f3a;padding-bottom:6px}.k{border-left:4px solid;padding:10px 14px;margin:10px 0;background:#171a21;border-radius:6px}.k b{font-size:15px}.d{color:#b8bcc6;margin:4px 0;font-size:13.5px;white-space:pre-line}.o{font-size:14px}.et{display:inline-block;font-size:11px;padding:1px 7px;border-radius:9px;margin-right:6px;color:#000;font-weight:700}table{border-collapse:collapse;width:100%;font-size:13px}td,th{border-bottom:1px solid #262b35;padding:5px 8px;text-align:left;vertical-align:top}th{color:#9aa0ac}.m{color:#8b919d;font-size:12.5px}li{margin:6px 0}'
  [void]$sb.Append("<!DOCTYPE html><html lang='tr'><head><meta charset='utf-8'><title>CS2 Teşhis Raporu</title><style>$css</style></head><body>")
  [void]$sb.Append("<h1>CS2 Çökme Teşhis Raporu</h1><div class='m'>$(HtmlKac $env:COMPUTERNAME) &middot; $(TZ (Get-Date)) &middot; son $Gun gün &middot; araç sürümü $Surum$(if (-not $Admin) { ' &middot; yönetici değil' })</div>")
  $say = @{}; foreach ($b in $Bulgular) { $say[$b.S] = 1 + [int]$say[$b.S] }
  [void]$sb.Append("<p>Özet: <b style='color:#e5484d'>$([int]$say[3]) kritik</b>, <b style='color:#f5a524'>$([int]$say[2]) uyarı</b>, $([int]$say[1]) bilgi. Kritiklerden başla, her seferinde <b>tek bir şeyi</b> değiştirip 1-2 gün oyna.</p>")
  if ($script:Yapilanlar.Count) {
    [void]$sb.Append("<div class='k' style='border-color:#30a46c'><b>Araç bunları senin için düzeltti</b><ul>")
    foreach ($y in $script:Yapilanlar) { [void]$sb.Append("<li>$(HtmlKac $y)</li>") }
    [void]$sb.Append('</ul></div>')
  }
  if ($script:ElleListe.Count) {
    [void]$sb.Append("<div class='k' style='border-color:#f5a524'><b>Bunları program yapamaz: sen ya da bilgisayardan anlayan biri yapmalı</b><ul>")
    foreach ($y in $script:ElleListe) { [void]$sb.Append("<li>$(HtmlKac $y)</li>") }
    [void]$sb.Append('</ul></div>')
  }
  [void]$sb.Append('<h2>Bulgular ve çözüm önerileri</h2>')
  foreach ($b in ($Bulgular | Sort-Object S -Descending)) {
    $e = $etiket[$b.S]
    [void]$sb.Append("<div class='k' style='border-color:$($e[1])'><span class='et' style='background:$($e[1])'>$($e[0])</span><b>$(HtmlKac $b.Baslik)</b>")
    if ($b.Detay) { [void]$sb.Append("<div class='d'>$(HtmlKac $b.Detay)</div>") }
    if ($b.Oneri) { [void]$sb.Append("<div class='o'>&#10140; $(HtmlKac $b.Oneri)</div>") }
    [void]$sb.Append('</div>')
  }
  [void]$sb.Append(@'
<h2>Belirtiye göre ne yapmalı</h2><ol>
<li><b>PC tamamen kapanıyor (mavi ekran yok):</b> güç kaynağı, sıcaklık, overclock/EXPO. PSU markası ve watt değeri önemli; ekran kartına iki ayrı PCIe kablosu takılı olsun. HWiNFO64'te "Sensors" açık bırakıp oyna, kapanınca son değerlere bak.</li>
<li><b>Sadece CS2 kapanıyor:</b> dosya bütünlüğünü doğrula, başlatma seçeneklerini boşalt, tüm overlay'leri (Steam, Discord, Afterburner, FACEIT, Nahimic) kapat, ekran kartı sürücüsünü DDU ile temiz kur, sayfa dosyası otomatik olsun.</li>
<li><b>CS2 ile birlikte Steam de kapanıyor:</b> genelde sistem kararsızlığı ya da bellek tükenmesi: EXPO/XMP ve PBO kapatıp dene, Başlat menüsüne "Windows Bellek Tanılama" yazıp çalıştır, Yönetici CMD'de <code>sfc /scannow</code>.</li>
</ol>
'@)
  [void]$sb.Append('<h2>Sistem bilgisi</h2><table>')
  foreach ($k in $sis.Keys) { [void]$sb.Append("<tr><th>$(HtmlKac $k)</th><td>$(HtmlKac $sis[$k])</td></tr>") }
  [void]$sb.Append('</table>')
  if ($izlemeOzet) {
    [void]$sb.Append("<h2>İzleme kaydının son değerleri (PC kapandıysa kapanmadan hemen önce)</h2><table><tr><th>Zaman</th><th>CPU %</th><th>CPU perf %</th><th>Boş RAM MB</th><th>GPU %</th><th>GPU °C</th><th>GPU W</th><th>ACPI °C</th><th>CS2</th></tr>")
    foreach ($r in $izlemeOzet.Sonlar) { [void]$sb.Append("<tr><td>$(HtmlKac $r.Zaman)</td><td>$(HtmlKac $r.CPU_Yuk)</td><td>$(HtmlKac $r.CPU_Perf)</td><td>$(HtmlKac $r.Bos_RAM_MB)</td><td>$(HtmlKac $r.GPU_Yuk)</td><td>$(HtmlKac $r.GPU_Sicaklik)</td><td>$(HtmlKac $r.GPU_Guc_W)</td><td>$(HtmlKac $r.ACPI_Sicaklik)</td><td>$(HtmlKac $r.CS2)</td></tr>") }
    [void]$sb.Append('</table>')
  }
  [void]$sb.Append("<h2>Olay zaman çizelgesi</h2>")
  if ($Zaman.Count) {
    [void]$sb.Append('<table><tr><th>Zaman</th><th>Olay</th><th>Açıklama</th></tr>')
    foreach ($z in ($Zaman | Sort-Object T -Descending | Select-Object -First 100)) { [void]$sb.Append("<tr><td>$(TZ $z.T)</td><td>$(HtmlKac $z.Tur)</td><td>$(HtmlKac $z.Acik)</td></tr>") }
    [void]$sb.Append('</table>')
  } else { [void]$sb.Append('<p class="m">Kayıt yok.</p>') }
  [void]$sb.Append("<p class='m'>Bu rapor sadece okuma yapılarak oluşturuldu, sistemde hiçbir ayar değiştirilmedi.</p></body></html>")

  $ad = 'CS2_Teshis_Raporu_{0:yyyyMMdd_HHmm}.html' -f (Get-Date)
  $yol = Join-Path $Cikti $ad
  [IO.File]::WriteAllText($yol, $sb.ToString(), (New-Object Text.UTF8Encoding $true))

  # Gönderim paketi: rapor + son minidumplar + son izleme kaydı
  $paket = Join-Path $Cikti 'gonder'
  Remove-Item -Recurse -Force $paket
  [void](New-Item -ItemType Directory -Force -Path $paket)
  Copy-Item $yol $paket
  $minidump | Select-Object -First 5 | Copy-Item -Destination $paket
  if ($iz) { Copy-Item $iz.FullName $paket }
  $zip = Join-Path $Cikti 'CS2_Teshis_GONDER.zip'
  Remove-Item -Force $zip
  Compress-Archive -Path (Join-Path $paket '*') -DestinationPath $zip -Force
  Remove-Item -Recurse -Force $paket

  Write-Host ''
  foreach ($b in ($Bulgular | Sort-Object S -Descending | Select-Object -First 8)) {
    $renk = switch ($b.S) { 3 { 'Red' } 2 { 'Yellow' } 1 { 'Cyan' } default { 'Green' } }
    Write-Host ("[{0}] {1}" -f $etiket[$b.S][0], $b.Baslik) -ForegroundColor $renk
  }
  Write-Host ''
  Write-Host "Rapor: $yol" -ForegroundColor Green
  Write-Host "Gönderilecek paket: $zip" -ForegroundColor Green
  if (-not $Acma) { Start-Process explorer.exe -ArgumentList "`"$yol`"" }
}

# ---------- İZLEME ----------
function Izle {
  $dosya = Join-Path $Cikti ('izleme_{0:yyyyMMdd_HHmmss}.csv' -f (Get-Date))
  $nvsmi = (Get-Command nvidia-smi.exe | Select-Object -First 1).Source
  if (-not $nvsmi -and (Test-Path "$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe")) { $nvsmi = "$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe" }
  # Hızlı sayaçlar (İngilizce adlar Türkçe Windows'ta da çalışır); olmazsa CIM'e düşer
  $pcHazir = $false
  try {
    $pcCpu = New-Object Diagnostics.PerformanceCounter('Processor', '% Processor Time', '_Total')
    $pcPerf = New-Object Diagnostics.PerformanceCounter('Processor Information', '% Processor Performance', '_Total')
    $pcBos = New-Object Diagnostics.PerformanceCounter('Memory', 'Available MBytes')
    $pcCommit = New-Object Diagnostics.PerformanceCounter('Memory', '% Committed Bytes In Use')
    [void]$pcCpu.NextValue(); [void]$pcPerf.NextValue(); [void]$pcBos.NextValue(); [void]$pcCommit.NextValue()
    $pcHazir = $true
  } catch { $pcHazir = $false }
  $fs = New-Object IO.FileStream($dosya, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
  $sw = New-Object IO.StreamWriter($fs, (New-Object Text.UTF8Encoding $true))
  $sw.WriteLine('Zaman;CPU_Yuk;CPU_Perf;Bos_RAM_MB;Commit_Yuzde;GPU_Yuk;GPU_Sicaklik;GPU_Guc_W;GPU_MHz;ACPI_Sicaklik;CS2;CS2_RAM_MB')
  $sw.Flush(); $fs.Flush($true)
  Write-Host ''
  Write-Host 'İZLEME BAŞLADI. Bu pencereyi KAPATMA, küçült ve CS2 oyna.' -ForegroundColor Green
  Write-Host 'Her 2 saniyede bir değerler diske yazılır. PC kapanırsa, açılınca CS2_DUZELT dosyasına çift tıkla;' -ForegroundColor Green
  Write-Host 'rapor kapanmadan hemen önceki sıcaklık ve yükleri gösterir. Durdurmak için Ctrl+C.' -ForegroundColor Green
  if (-not $nvsmi) { Write-Host 'Not: NVIDIA olmayan kartta GPU sıcaklığı okunamaz; CPU/GPU sıcaklığı için HWiNFO64 önerilir.' -ForegroundColor DarkYellow }
  Write-Host "Kayıt: $dosya"
  Write-Host ''
  try {
    while ($true) {
      $t0 = Get-Date
      if ($pcHazir) {
        $cpuY = [math]::Round($pcCpu.NextValue()); $cpuP = [math]::Round($pcPerf.NextValue())
        $bos = [math]::Round($pcBos.NextValue()); $commit = [math]::Round($pcCommit.NextValue())
      } else {
        $cpuY = (Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'").PercentProcessorTime
        $cpuP = (Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'").PercentProcessorPerformance
        $bos = [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1024)
        $commit = (Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory).PercentCommittedBytesInUse
      }
      $gpuY = ''; $gpuT = ''; $gpuW = ''; $gpuMhz = ''
      $eng = @(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine | Where-Object { $_.Name -like '*engtype_3D' })
      if ($eng.Count) { $gpuY = [math]::Min(100, [int](($eng | Measure-Object UtilizationPercentage -Sum).Sum)) }
      if ($nvsmi) {
        $n = (& $nvsmi --query-gpu=utilization.gpu,temperature.gpu,power.draw,clocks.gr --format=csv,noheader,nounits | Select-Object -First 1) -split ',\s*'
        $w = 0.0
        if ($n.Count -ge 4) {
          $gpuY = $n[0]; $gpuT = $n[1]; $gpuMhz = $n[3]
          if ([double]::TryParse($n[2], [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$w)) { $gpuW = [math]::Round($w) }
        }
      }
      $acpi = ''
      $tz = @(Get-CimInstance Win32_PerfFormattedData_Counters_ThermalZoneInformation | Where-Object { $_.Temperature -gt 0 })
      if ($tz.Count) { $acpi = [math]::Round((($tz | Measure-Object Temperature -Maximum).Maximum) - 273.15) }
      $p = Get-Process cs2 | Select-Object -First 1
      $cs2 = if ($p) { 1 } else { 0 }
      $cs2Ram = if ($p) { [math]::Round($p.WorkingSet64 / 1MB) } else { '' }
      $satir = @($t0.ToString('yyyy-MM-dd HH:mm:ss'), $cpuY, $cpuP, $bos, $commit, $gpuY, $gpuT, $gpuW, $gpuMhz, $acpi, $cs2, $cs2Ram) -join ';'
      $sw.WriteLine($satir); $sw.Flush(); $fs.Flush($true)
      $gs = if ($gpuT) { " $gpuT°C ${gpuW}W" } else { '' }
      Write-Host ("`r{0}  CPU %{1,-3} GPU %{2,-3}{3}  Boş RAM {4} MB  CS2: {5}      " -f $t0.ToString('HH:mm:ss'), $cpuY, $gpuY, $gs, $bos, $(if ($cs2) { 'açık' } else { 'kapalı' })) -NoNewline
      $kalan = 2000 - ((Get-Date) - $t0).TotalMilliseconds
      if ($kalan -gt 0) { Start-Sleep -Milliseconds ([int]$kalan) }
    }
  } finally {
    $sw.WriteLine('#BITTI'); $sw.Flush(); $sw.Close()
    Write-Host ''
    Write-Host 'İzleme durdu.'
  }
}

# ---------- DÜZELT ----------
# Sadece güvenli, geri alınabilir yazılım düzeltmeleri. Her adım E/H ile sorulur.
$RiskliSecenek = '(?<!\S)(-allow_third_party_software|-vulkan|-threads\s+\d+|-high|-noreflex|-tickrate\s+\d+|\+mat_\w+\s+\S+)(?!\S)'

function Sor([string]$soru) {
  Write-Host ''
  if ($Deneme) { Write-Host "$soru [E/H] -> (deneme modu: H)" -ForegroundColor DarkGray; return $false }
  if ($Otomatik) { Write-Host "$soru -> EVET (otomatik)" -ForegroundColor DarkGray; return $true }
  (Read-Host "$soru [E/H]") -match '^\s*(e|evet|y|yes)\s*$'
}

function Duzelt {
  if (-not $Admin -and -not $Deneme) {
    Write-Host 'Yönetici izni verilmedi. Pencereyi kapat, CS2_DUZELT dosyasına tekrar çift tıkla ve çıkan pencerede EVET de.' -ForegroundColor Red
    return
  }
  $log = Join-Path $Cikti ('duzeltmeler_{0:yyyyMMdd_HHmm}.txt' -f (Get-Date))
  function Kaydet([string]$s) { Add-Content -LiteralPath $log -Value ('{0:dd.MM.yyyy HH:mm}  {1}' -f (Get-Date), $s) -Encoding UTF8; [void]$script:Yapilanlar.Add((($s -split ' Geri almak için')[0])) }
  function Sorun([string]$s) { Write-Host ''; Write-Host "SORUN: $s" -ForegroundColor Yellow }
  $yapilan = 0; $bulunan = 0; $yenidenBaslat = $false

  Write-Host ''
  Write-Host '=============== OTOMATİK DÜZELTME ===============' -ForegroundColor Cyan
  Write-Host 'Her değişiklikten önce sorulur. H dersen o adımda hiçbir şey yapılmaz.'
  Write-Host "Yapılanlar ve geri alma yolları buraya yazılır: $log"
  Write-Host "Son $Gun günün kayıtları inceleniyor..." -ForegroundColor Cyan

  # --- tespit ---
  $cok = @(foreach ($e in (Olaylar @{ LogName = 'Application'; ProviderName = 'Application Error'; Id = 1000 })) { ([string](Al (Veri $e) 'AppName' 0)).ToLower() })
  $cs2Cokme = @($cok | Where-Object { $_ -eq 'cs2.exe' }).Count
  $steamCokme = @($cok | Where-Object { $_ -match '^steam(service)?\.exe$' }).Count
  $webCokme = @($cok | Where-Object { $_ -eq 'steamwebhelper.exe' }).Count
  $digerUyg = @($cok | Where-Object { $_ -and $_ -notmatch '^(cs2|steam|steamwebhelper|steamservice)\.exe$' } | Sort-Object -Unique).Count
  $bsod = @(Olaylar @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001 }).Count
  $ani = @(Olaylar @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41 }).Count
  $whea = @(Olaylar @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger' }).Count

  # --- 0) geri yükleme noktası ---
  if (Sor 'Değişikliklerden önce sistem geri yükleme noktası oluşturulsun mu? (önerilir; kapalıysa Sistem Koruması açılır)') {
    try {
      Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
      Checkpoint-Computer -Description 'CS2 Teshis duzeltme oncesi' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
      Write-Host 'Geri yükleme noktası hazır (Windows son 24 saatte zaten oluşturduysa yenisini atlar).' -ForegroundColor Green
      Kaydet 'Geri yükleme noktası: "CS2 Teshis duzeltme oncesi". Geri almak için: Başlat > "Geri yükleme noktası oluştur" > Sistem Geri Yükleme.'
    } catch { Write-Host "Oluşturulamadı: $($_.Exception.Message)" -ForegroundColor Yellow }
  }

  # --- 1) sayfa dosyası ---
  $cs = Get-CimInstance Win32_ComputerSystem
  $pfMB = (@(Get-CimInstance Win32_PageFileUsage) | Measure-Object AllocatedBaseSize -Sum).Sum
  if (-not $cs.AutomaticManagedPagefile -and $pfMB -lt 8000) {
    $bulunan++
    Sorun "Sanal bellek (sayfa dosyası) $(if ($pfMB) { "$pfMB MB, çok küçük" } else { 'KAPALI' }). Bellek dolunca CS2 ve Steam kapanır."
    if (Sor 'Sayfa dosyası "Otomatik yönet" yapılsın mı? (yeniden başlatma gerekir)') {
      try {
        Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $true } -ErrorAction Stop
        Write-Host 'Tamam.' -ForegroundColor Green; $yapilan++; $yenidenBaslat = $true
        Kaydet "Sayfa dosyası otomatik yapıldı (önceden: $(if ($pfMB) { "$pfMB MB elle" } else { 'kapalı' })). Geri almak için: Sistem > Gelişmiş sistem ayarları > Performans > Gelişmiş > Sanal bellek."
      } catch { Write-Host "Yapılamadı: $($_.Exception.Message)" -ForegroundColor Red }
    }
  }

  # --- 2) Nahimic / Sonic Studio servisleri ---
  $sv = @(Get-Service | Where-Object { ($_.Name + ' ' + $_.DisplayName) -match 'Nahimic|A-Volute|Sonic Studio|SonicStudio' -and $_.StartType -ne 'Disabled' })
  if ($sv.Count) {
    $bulunan++
    Sorun ("Oyunlarda çökme yaptığı bilinen ses servisi çalışıyor: " + (($sv | ForEach-Object { $_.DisplayName }) -join ', '))
    if (Sor 'Bu servisler durdurulup devre dışı bırakılsın mı? (ses çalışmaya devam eder, sadece efekt yazılımı kapanır)') {
      foreach ($s in $sv) {
        $eski = $s.StartType
        Stop-Service -Name $s.Name -Force
        Set-Service -Name $s.Name -StartupType Disabled
        Kaydet "Servis kapatıldı: $($s.Name) (önceden $eski). Geri almak için Yönetici PowerShell: Set-Service -Name '$($s.Name)' -StartupType $eski"
      }
      Write-Host 'Tamam.' -ForegroundColor Green; $yapilan++
    }
  }

  # --- 3) başlangıçta açılan overlay / RGB / "hızlandırıcı" programlar ---
  $desen = 'Afterburner|RTSS|RivaTuner|Overwolf|Medal|NZXT|iCUE|Armoury|SignalRGB|Wallpaper|Lively|Cortex|Driver ?Booster|SystemCare|Nahimic'
  $runlar = @(
    @{ Kok = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; Onay = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' },
    @{ Kok = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Onay = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' },
    @{ Kok = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Onay = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32' }
  )
  $acilis = @()
  foreach ($r in $runlar) {
    $k = Get-Item -LiteralPath $r.Kok
    if (-not $k) { continue }
    foreach ($ad in $k.GetValueNames()) {
      if (-not $ad -or "$ad $($k.GetValue($ad))" -notmatch $desen) { continue }
      $onay = (Get-ItemProperty -LiteralPath $r.Onay -Name $ad).$ad
      if ($onay -and ($onay[0] -band 1)) { continue }   # zaten kapalı
      $acilis += [pscustomobject]@{ Ad = $ad; Onay = $r.Onay }
    }
  }
  if ($acilis.Count) {
    $bulunan++
    Sorun ('Windows açılışında başlayan overlay/RGB/hızlandırıcı programlar: ' + (($acilis | ForEach-Object { $_.Ad }) -join ', '))
    if (Sor 'Bunlar Windows açılışından çıkarılsın mı? (program silinmez, istersen elle açarsın)') {
      $kapali = [byte[]](@(3, 0, 0, 0) + [BitConverter]::GetBytes((Get-Date).ToFileTime()))
      foreach ($a in $acilis) {
        if (-not (Test-Path -LiteralPath $a.Onay)) { [void](New-Item -Path $a.Onay -Force) }
        [void](New-ItemProperty -LiteralPath $a.Onay -Name $a.Ad -PropertyType Binary -Value $kapali -Force)
        Kaydet "Açılıştan çıkarıldı: $($a.Ad). Geri almak için: Görev Yöneticisi > Başlangıç uygulamaları > $($a.Ad) > Etkinleştir."
      }
      Write-Host 'Tamam (bir sonraki açılışta geçerli).' -ForegroundColor Green; $yapilan++
    }
  }

  # --- 4) Steam: başlatma seçenekleri ve appcache ---
  $steamYol = (Get-ItemProperty 'HKCU:\Software\Valve\Steam').SteamPath
  if (-not $steamYol) { $steamYol = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam').InstallPath }
  $steamYol = ([string]$steamYol) -replace '/', '\'
  $lc = $null; $lcMetin = $null; $grup = $null; $yeniSecenek = $null
  if ($steamYol) { $lc = Get-ChildItem "$steamYol\userdata\*\config\localconfig.vdf" | Sort-Object LastWriteTime -Descending | Select-Object -First 1 }
  if ($lc) {
    $lcMetin = [IO.File]::ReadAllText($lc.FullName)
    $m = [regex]::Match($lcMetin, '"730"\s*\{(?:[^{}]|\{[^{}]*\})*?"LaunchOptions"\s+"((?:[^"\\]|\\.)*)"')
    if ($m.Success -and $m.Groups[1].Value -match $RiskliSecenek) {
      $grup = $m.Groups[1]
      $yeniSecenek = (([regex]::Replace($grup.Value, $RiskliSecenek, '')) -replace '\s{2,}', ' ').Trim()
    }
  }
  $appcache = Join-Path $steamYol 'appcache'
  $appcacheGerek = $steamYol -and ($steamCokme -gt 0 -or $webCokme -ge 5) -and (Test-Path -LiteralPath $appcache)
  if ($grup -or $appcacheGerek) {
    $bulunan++
    if ($grup) { Sorun "CS2 başlatma seçeneklerinde çökme yapabilecek ayar var: $($grup.Value)" }
    if ($appcacheGerek) { Sorun "Steam son $Gun günde $($steamCokme + $webCokme) kez çöktü; Steam önbelleği (appcache) bozuk olabilir." }
    $devam = $true
    if (Get-Process cs2) { Write-Host 'CS2 açık. Steam adımları için önce oyunu kapat, sonra düzeltmeyi tekrar çalıştır.' -ForegroundColor Yellow; $devam = $false }
    elseif (Get-Process steam) {
      if (Sor 'Bu adımlar için Steam kapanmalı. Steam kapatılsın mı?') {
        Start-Process explorer.exe 'steam://exit'; $script:SteamKapatildi = $true
        for ($i = 0; $i -lt 40 -and (Get-Process steam); $i++) { Start-Sleep -Seconds 1 }
        if (Get-Process steam) { Write-Host 'Steam kapanmadı. Steam''i elle kapatıp düzeltmeyi tekrar çalıştır.' -ForegroundColor Yellow; $devam = $false }
      } else { $devam = $false }
    }
    if ($devam -and $grup) {
      Write-Host "Şimdiki: $($grup.Value)"
      Write-Host "Yeni    : $(if ($yeniSecenek) { $yeniSecenek } else { '(boş)' })"
      if (Sor 'CS2 başlatma seçenekleri bu şekilde değiştirilsin mi? (eski dosya yedeklenir)') {
        $yedek = "$($lc.FullName).cs2teshis-$((Get-Date).ToString('yyyyMMdd_HHmm')).bak"
        Copy-Item -LiteralPath $lc.FullName -Destination $yedek
        $metin = $lcMetin.Substring(0, $grup.Index) + $yeniSecenek + $lcMetin.Substring($grup.Index + $grup.Length)
        [IO.File]::WriteAllText($lc.FullName, $metin, (New-Object Text.UTF8Encoding $false))
        Write-Host 'Tamam.' -ForegroundColor Green; $yapilan++
        Kaydet "CS2 başlatma seçenekleri '$($grup.Value)' -> '$yeniSecenek'. Yedek: $yedek. Geri almak için: Steam > CS2 > Özellikler > Başlatma seçenekleri'ne eskisini yaz."
      }
    }
    if ($devam -and $appcacheGerek) {
      if (Sor 'Steam önbelleği (appcache klasörü) silinsin mi? (oyunlar ve ayarlar silinmez, Steam açılınca yeniden oluşturur)') {
        Remove-Item -LiteralPath $appcache -Recurse -Force
        Write-Host 'Tamam.' -ForegroundColor Green; $yapilan++
        Kaydet "Steam appcache silindi: $appcache (Steam yeniden oluşturur, geri almaya gerek yok)."
      }
    }
  }

  # --- 5) bozuk sistem dosyaları ---
  if ($digerUyg -ge 3 -or $bsod -gt 0) {
    $bulunan++
    Sorun "Son $Gun günde $digerUyg farklı program çöktü, $bsod mavi ekran var. Windows sistem dosyaları bozuk olabilir."
    if (Sor 'Windows onarımı (DISM + sfc /scannow) çalıştırılsın mı? (15-30 dk sürer, internet gerekir, bu sırada oynama)') {
      Write-Host 'DISM çalışıyor...' -ForegroundColor Cyan
      $d = Start-Process "$env:SystemRoot\System32\Dism.exe" -ArgumentList '/Online', '/Cleanup-Image', '/RestoreHealth' -NoNewWindow -Wait -PassThru
      Write-Host 'sfc çalışıyor...' -ForegroundColor Cyan
      $f = Start-Process "$env:SystemRoot\System32\sfc.exe" -ArgumentList '/scannow' -NoNewWindow -Wait -PassThru
      Write-Host 'Bitti.' -ForegroundColor Green; $yapilan++; $yenidenBaslat = $true
      Kaydet "DISM RestoreHealth (çıkış kodu $($d.ExitCode)) ve sfc /scannow (çıkış kodu $($f.ExitCode)) çalıştı. Ayrıntı: C:\Windows\Logs\CBS\CBS.log. Geri almaya gerek yok."
    }
  }

  # --- 6) CS2 dosya doğrulama (Steam'i açar, en sona) ---
  if ($cs2Cokme -gt 0) {
    $bulunan++
    Sorun "CS2 son $Gun günde $cs2Cokme kez çöktü."
    if (Sor 'Steam''de CS2 dosya bütünlüğü doğrulaması başlatılsın mı? (Steam açılır, eksik/bozuk dosyaları indirir)') {
      Start-Process explorer.exe 'steam://validate/730'
      Write-Host 'Steam doğrulamayı başlattı; bitene kadar bekle.' -ForegroundColor Green; $yapilan++
      Kaydet 'Steam CS2 dosya doğrulaması başlatıldı (geri almaya gerek yok).'
    }
  }

  # --- elle yapılacaklar ---
  $elle = @()
  $ramHiz = (Get-CimInstance Win32_PhysicalMemory | Measure-Object ConfiguredClockSpeed -Maximum).Maximum
  $ddr5 = (@(Get-CimInstance Win32_PhysicalMemory)[0]).SMBIOSMemoryType -eq 34
  $ciddi = ($ani + $whea + $bsod) -gt 0
  if ($ani) { $elle += "PC $ani kez beklenmedik şekilde kapandı: güç kaynağını (watt/kalite, ekran kartına iki ayrı kablo), sıcaklıkları (HWiNFO64) ve prizi/uzatmayı kontrol et." }
  if ($ciddi -and (($ddr5 -and $ramHiz -gt 5600) -or (-not $ddr5 -and $ramHiz -gt 3200))) { $elle += "BIOS'ta EXPO/XMP'yi (RAM $ramHiz MT/s) ve PBO/overclock/undervolt ayarlarını kapatıp 1-2 gün test et." }
  if ($whea) { $elle += "$whea donanım hatası (WHEA) var: BIOS'ta 'Load Optimized Defaults' yap, BIOS'u güncelle." }
  $bios = Get-CimInstance Win32_BIOS
  if ([datetime]$bios.ReleaseDate -lt (Get-Date).AddMonths(-18)) { $elle += "BIOS eski ($(([datetime]$bios.ReleaseDate).ToString('dd.MM.yyyy'))): anakart üreticisinin sitesinden güncelle." }
  $gpu = Get-CimInstance Win32_VideoController | Where-Object { $_.Name -match 'NVIDIA|AMD|Radeon' } | Select-Object -First 1
  if ($gpu -and [datetime]$gpu.DriverDate -lt (Get-Date).AddMonths(-9)) { $elle += "Ekran kartı sürücüsü eski: DDU ile sil, güncel sürücüyü temiz kur." }

  Write-Host ''
  Write-Host '=============== SONUÇ ===============' -ForegroundColor Cyan
  if (-not $bulunan) { Write-Host 'Otomatik düzeltilebilecek yazılım sorunu bulunmadı.' -ForegroundColor Green }
  else { Write-Host "$bulunan sorun bulundu, $yapilan düzeltme yapıldı." -ForegroundColor Green }
  if ($yapilan) { Write-Host "Kayıt: $log" }
  if ($elle.Count) {
    Write-Host ''
    Write-Host 'Program bunları düzeltemez, elle yapılmalı:' -ForegroundColor Yellow
    foreach ($x in $elle) { Write-Host " - $x" -ForegroundColor Yellow }
    if ($gpu -and -not $Otomatik -and (Sor 'Ekran kartı sürücüsü indirme sayfası açılsın mı?')) {
      $url = if ($gpu.Name -match 'NVIDIA') { 'https://www.nvidia.com/tr-tr/drivers/' } else { 'https://www.amd.com/en/support/download/drivers.html' }
      Start-Process explorer.exe $url
    }
  }
  if ($yenidenBaslat) { Write-Host ''; Write-Host 'Değişikliklerin geçerli olması için PC''yi yeniden başlat.' -ForegroundColor Cyan }
  $script:YenidenBaslat = $yenidenBaslat; $script:ElleListe = $elle
}

# ---------- TEK TUŞ ----------
function TekTus {
  Clear-Host
  Write-Host '==================================================' -ForegroundColor Cyan
  Write-Host '        CS2 ÇÖKME TEŞHİS VE DÜZELTME' -ForegroundColor Cyan
  Write-Host '==================================================' -ForegroundColor Cyan
  Write-Host ''
  Write-Host 'Bu araç çökme nedenlerini bulur ve düzeltebildiklerini kendisi düzeltir.'
  Write-Host ''
  Write-Host ' - Önce geri yükleme noktası alınır, her şey geri alınabilir.'
  Write-Host ' - CS2 ve Steam açıksa kapatılır.'
  Write-Host ' - 2 ile 30 dakika sürebilir. Pencereyi KAPATMA.'
  Write-Host ''
  if (-not $Admin -and -not $Deneme) {
    Write-Host 'Yönetici izni verilmedi.' -ForegroundColor Red
    Write-Host 'Pencereyi kapat, CS2_DUZELT dosyasına tekrar çift tıkla ve çıkan pencerede EVET de.' -ForegroundColor Red
    return
  }
  if (-not $Deneme) { [void](Read-Host 'Başlamak için ENTER tuşuna bas') }
  if (Get-Process cs2) {
    Write-Host 'CS2 kapatılıyor...'
    if (-not $Deneme) { Stop-Process -Name cs2 -Force; Start-Sleep -Seconds 3 }
  }
  $script:Otomatik = $true
  Duzelt
  Rapor
  if ($script:SteamKapatildi -and -not (Get-Process steam)) { Start-Process explorer.exe 'steam://open/main' }
  $zip = Join-Path $Cikti 'CS2_Teshis_GONDER.zip'
  Write-Host ''
  Write-Host '======================= BİTTİ =======================' -ForegroundColor Green
  Write-Host "$($script:Yapilanlar.Count) düzeltme yapıldı. Ayrıntılar tarayıcıda açılan raporda." -ForegroundColor Green
  if ($script:ElleListe.Count) { Write-Host 'Programın yapamadığı işler raporun en üstünde turuncu kutuda yazıyor.' -ForegroundColor Yellow }
  if ($script:YenidenBaslat) { Write-Host 'Şimdi bilgisayarı YENİDEN BAŞLAT.' -ForegroundColor Cyan }
  Write-Host 'Açılan klasördeki CS2_Teshis_GONDER.zip dosyasını arkadaşına gönder.' -ForegroundColor Green
  if (-not $Acma) { Start-Process explorer.exe -ArgumentList "/select,`"$zip`"" }
}

# ---------- MENÜ ----------
if ($Mod -eq 'rapor') { Rapor; return }
if ($Mod -eq 'izle') { Izle; return }
if ($Mod -eq 'duzelt') { Duzelt; return }
if ($Mod -eq 'tektus') { TekTus; return }
while ($true) {
  Write-Host ''
  Write-Host '=========== CS2 ÇÖKME TEŞHİS ARACI ===========' -ForegroundColor Cyan
  if (-not $Admin) { Write-Host '(Yönetici değil: bazı bilgiler eksik kalır)' -ForegroundColor DarkYellow }
  Write-Host ' 1) Teşhis raporu oluştur (önce bunu yap)'
  Write-Host ' 2) Oyun sırasında izleme başlat (CS2 oynarken açık bırak)'
  Write-Host ' 3) RAM testi (Windows Bellek Tanılama, PC yeniden başlar)'
  Write-Host ' 4) Otomatik düzelt (her adımı sorar)'
  Write-Host ' 5) Çıkış'
  $s = Read-Host 'Seçim'
  switch ($s) {
    '1' { Rapor }
    '2' { Izle }
    '3' { Start-Process "$env:SystemRoot\System32\mdsched.exe" }
    '4' { Duzelt }
    '5' { return }
  }
}
