# MİMARİ: godot-demo

İngilizce sürüm: [ARCHITECTURE.md](ARCHITECTURE.md). Fonksiyon fonksiyon ayrıntı: [guide/tr/godot-demo/part-1.md](../guide/tr/godot-demo/part-1.md). Dizin: [guide/tr/godot-demo/README.md](../guide/tr/godot-demo/README.md).

Burada geçen kelimeler. Ansekai oyun backend'idir. Tsunagi onun io_uring ağ motorudur. Node, oyun sunucusu makinesidir. Room, bir node üzerinde çalışan oyun oturumudur. Kumi, panelin görsel betik aracıdır; Luau room betiğini üretir. World (dünya), room'un hareketleri denetleyebilmesi için yüklenen sabit gövdeler (zemin, duvar) kümesidir. Sync, hareketli gövdeleri oyuncular arasında kopyalayan `AnsekaiSync` özelliğidir.

## 1. Parçalar ve nasıl konuşurlar

```
 +------------------ Godot demo (bu modül) ---------------------+
 | main.tscn -> main.gd (Main node, grup "party")                 |
 |   |  dünyayı ve arayüzü kodla kurar, `ansekai` istemcisi sahibi|
 |   |  walk() kendi küpünü hareket ettirir                       |
 |   v                                                            |
 | cube.tscn -> cube.gd (CharacterBody3D) + alt node AnsekaiSync  |
 |   diğer oyuncuların kopyalarını sync sistemi üretir (prefab)   |
 +--------|-------------------------------------------------------+
          | AnsekaiClient / AnsekaiRoom (addons/ansekai, native)
          v
   Ansekai sunucusu --- node üzerindeki room cubes.luau çalıştırır
                        (Kumi, cubes.kumi.json'dan üretir)
```

- İstemcide oyun durumunun tek sahibi `main.gd`'dir. `cube.gd`, `party` grubu üzerinden `main.scores`'u okur.
- Oyun kurallarının (mücevher, puan, isim) tek sahibi `cubes.luau`'dur. İstemci sadece room'un söylediğini çizer.
- `test/e2e.gd`, `test/party.gd` ve `test/local.gd` ayrı `SceneTree` betikleridir. Demo arayüzünü kullanmazlar; tek istisna `main.tscn`'i örnekleyen `party.gd play`'dir.

## 2. Ana veri akışları

Katılma:

```
Play tıklanır -> play()
  me() -> (guest()) -> rooms.list -> (rooms.create) -> make_cube() -> join(room_id)
  sinyaller: joined -> on_joined (hello gönder, HUD göster)
             state_changed -> on_state ; message -> on_message
             failed / closed / lost -> stop(mesaj)
```

Mücevher alma:

```
istemci: walk() -> kendi küpü hareket eder -> AnsekaiSync konumu yollar
room tick: ansekai.room.sync.position(id) mücevhere yakın mı?
   evet -> score+1, yeni mücevher yeri, state gems/<i>, broadcast {kind="pick"},
           ansekai.data.increment(player,"gems",1), state players/<id>
istemci: on_state (gems, scores, tablo)  on_message (toast, burst)
```

Diğer oyuncuların küpleri: sync sistemi `cube.tscn` kopyaları üretir, çünkü `project.godot` içindeki `ansekai/sync/scenes` o sahneyi listeler; `cube.gd` `_process` onları `main.scores[sync.owner_id]` ile boyar ve adlandırır.

Test akışları: `e2e.gd run` sırayla guest, e-postayla gelen kodlar, content, Player Data, realtime, dosyalar, iptal, room adımlarını yapar; sonra isteğe bağlı `exported`, `synced`, `held`. `party.gd export` arena dünyasını yükler; `party.gd play` oynar ve hile dener.

## 3. Durum ve nerede durur

- Bellek (istemci): `main.gd` içinde `ansekai`, `room`, `me`, `cube`, `gems`, `scores`, kamera açıları, arayüz node'ları; `cube.gd` içinde `hue`, `label_text`.
- Bellek (room): `cubes.luau` içinde Luau globalleri `players` ve `gems`, ve room state anahtarları `gems/<i>`, `players/<id>`. Room ile birlikte yok olurlar.
- Veritabanı: `ansekai.data.increment` ile Player Data sayacı `gems` (room bitince de kalır). Guest hesapları sunucuda açılır.
- Dosyalar: `user://cube-party.cfg` (`ConfigFile`, bölüm `play`, anahtarlar `url`, `key`, `name`; makinedeki tüm pencereler paylaşır); `--profile=` verilirse `user://ansekai-<profile>.json` oturum dosyası (verilmezse eklentinin varsayılan `storage_path`'i; belirsiz: varsayılan yol eklentidedir, burada değil). Testler `storage_path = ""` yapar, oturum kaydedilmez. `e2e.gd` ayrıca `user://godot.copy` yazar.

## 4. İş parçacıkları (thread) ve kilitler

Demo kodu Godot ana thread'inde çalışan tek thread'li GDScript'tir. Kilit yoktur. `e2e.gd`, `AnsekaiClient`'ında `threads = 2` ayarlar (eklentinin işçi thread'leri; belirsiz: tam olarak ne yaptıkları, bkz. `godot-src`). Bekleme `done` sinyalleri üzerinde `await` ve kare döngüleriyle (`until`) yapılır, yani hiçbir şey bloklanmaz. Testlerde `Engine.max_fps = 60` vardır çünkü senkron gövde hareketleri karede bir gider. Room, Luau'yu node üzerinde kendi sandbox'ında, her seferinde bir tick olarak çalıştırır.

## 5. Nasıl bozulur, nasıl toparlanır

- Sunucuya ulaşılamaz, guest girişi kapalı, room ya da şablon yok: `play`, `stop(why)` çağırır; mesajı gösterir, Play'i tekrar açar, küpü ve mücevherleri siler, `gems` ve `scores`'u temizler.
- `failed`, `closed`, `lost` olayları da mesajla `stop` çağırır. Otomatik yeniden bağlanma yoktur: oyuncu Play'e tekrar basar.
- Hile ya da duvara çarpma: room küpü geri koyar ve `corrected` sinyali gelir (iki testte de denenir).
- Testler: `fail(step, detail)` `FAILED step: detail` yazar ve `quit(1)` yapar. Zaman aşımları kare ya da saniye bazlıdır (`until` 20 sn, katılma 600 kare, realtime 300 kare).
- `stop`, `room.leave()` çağırmaz (belirsiz: `room`'u bırakmak onu serbest bırakır mı; kod bunu elle yapmaz).

## 6. Güvenlik sınırları

- Güvenilen: puan hakkında istemciden hiçbir şeye güvenilmez. Room, kabul ettiği konumdan (`ansekai.room.sync.position`) mücevher almayı hesaplar; konum, odanın şablonunun `res://cube.tscn`'e verdiği hız (Ansekai 1.18'e kadar olan sunucularda `cube.tscn`'deki `max_speed`, 11.0) ve dışa aktarılan dünya duvarlarıyla sınırlıdır.
- Güvenilmeyen: başka bir oyuncunun adlandırdığı sahne. Kopya yalnızca oyunun listesindeki bir sahneden üretilir, geri kalan her şey bir uyarı verir.
- Room betiğinin denetledikleri: `hello` ismi en çok 16 karakterlik bir string olmalı, değilse yok sayılır. İstemcideki edit kutusu da 16 ile sınırlar.
- İstemcinin denetledikleri: boş game key `play`'i durdurur; `on_message` yalnızca `kind == "pick"` olan Dictionary kabul eder.
- Sırlar: game key kutusu `secret = true`'dur. Key ve url `user://cube-party.cfg` içinde saklanır. `main.gd`'deki varsayılan `game_key` yerel geliştirme anahtarıdır. World yüklemek deploy key (`ansekai_dk_...`) ister; yanlışı 401 vermelidir (test edilir).

## 7. Performans sınırları

- 6 mücevher, 6 satırlık tablo, 16 karakterlik isim, toast 3.1 sn yaşar, burst 10 parça yapar.
- `cube.gd` `_process`, her kopya için her karede `party` grubunu arar; demo için yeter, yüzlerce küp için yetmez.
- Hız payı: `SPEED` 6 artı `JUMP` 7.5, odanın izin verdiği hızın, 11.0'ın altında kalmalı, yoksa room küpü düzeltir.
- Arena: zemin 40x40, duvarlar artı eksi 20.25'te; mücevherler -17..17.

## 8. Nasıl test edilir

- `test/e2e.gd`: eklenti özellikleri gerçek sunucuya karşı (`run`, `exported`, `synced`, `held`, yardımcılar `ball_scene`, `walk`, `until`, `fail`).
- `test/party.gd`: gerçek demonun `export_arena` ve `play` adımları, x = 24'te sahte hile dahil.
- `test/local.gd`: eklentinin sunucusuz karar verdikleri: kopyanın hangi sahnelerden üretildiği, bir world'ün hangi home'a gittiği, deploy key dosyasını kimin okuduğu ve bir client'ın kendi sinyalinin işleyicisinde bitebildiği. E-postayla gelen kodların çağrılarına betiğin içindeki küçük bir sunucu cevap verir.
- `test/hero.tscn` test karakteridir.
- İlk ikisi `Ansekai/backend/tests/e2e/native.py` ile `godot --headless --path demo --script res://test/<ad>.gd -- <argümanlar>` olarak başlatılır. Başarı `ok` ve çıkış kodu 0'dır.
- Gerekenler: yayınlanmış test içeriği (tr metinleri, `shop.gems = 120`), world sürümü 1 için temiz bir oyun, `cubes` şablonu, Guest girişi açık.

## 9. Nasıl eklenir ya da değiştirilir

1. Yeni kural ya da puan kaynağı: panelde Kumi grafiğini (`cubes.kumi.json`) düzenle, kaydet, `cubes.luau` yeniden üretilir. Yeni state anahtarı yazıyorsa `main.gd` `on_state` içinde oku. `cubes.luau`'yu asla elle düzenleme.
2. Daha hızlı küp: `main.gd`'de `SPEED` ile odanın şablonunda `res://cube.tscn`'in hızını birlikte yükselt (Ansekai 1.18'e kadar olan bir sunucu için `cube.tscn`'de `max_speed`).
3. Farklı arena: `main.tscn` şekillerini düzenle, dünyayı yeniden dışa aktarıp yükle, grafikteki mücevher aralığını, `build_world` içindeki kuleleri ve `test/party.gd` içindeki `19.75` denetimlerini değiştir.
4. Yeni eklenti testi: `test/e2e.gd` `run` içine `return fail(...)` ile biten bir blok ekle; world testleri için `held` gibi bir fonksiyon yaz.
5. HUD'a daha fazla şey: node'u `build_ui` içinde oluştur, `update_board` ya da `_process` içinde doldur.
6. Yeni senkron şey: bir `AnsekaiSync` alt node'u ekle, sahnesini **Project Settings › Ansekai › Sync › Scenes** listesine koy (ya da `AnsekaiSync.register`) ve yoluna odanın şablonunda bir şekil ve hız ver.
