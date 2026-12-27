# godot-demo — bölüm 2: eklentinin betikleri

## Bu bölüm nedir

Eklentinin GDScript yarısı, `demo/addons/ansekai` içinde. Bir oyun bu klasörü kopyalar. Kullandığı `AnsekaiClient` ve `AnsekaiRoom` sınıfları kütüphaneden gelir (rehber modülü `godot-src`). Burada üç şey vardır: bir room'un her istemcisinde aynı olan gövdeler (`sync/`), sunucunun hareketleri karşılaştırdığı world'ler (`world/`) ve ikisinin editör tarafı (`plugin.gd`).

```
kendi gövdesi: AnsekaiSync._process -> SyncRooms.spawn -> room.sync_spawn (sahnesinin yolu)
               her karede -> room.sync_move
başkasınınki:  room.sync_spawned -> SyncRooms._make -> yol oyunun listesinde mi?
                 evet  -> load + instantiate + _become_copy -> her karede _draw
                 hayır -> nasıl ekleneceğini söyleyen bir uyarı, hiçbir şey üretilmez
```

## Dosyalar

### `sync/sync_rooms.gd` — başkalarının gövdelerinin kopyaları

`AnsekaiSyncRooms` autoload'u. Onu eklenti ekler; eklenti kapalıyken ilk `AnsekaiSync` onu `of(tree)` ile yapar.

Sahne listesi:

- `SCENES`: `ansekai/sync/scenes` proje ayarı, yollardan oluşan bir `PackedStringArray`; **Project Settings › Ansekai › Sync › Scenes** altındadır.
- `register(scene)`: listeye bir yol ya da bir `PackedScene` ekler. `res://` sahnesi olmayan bir şey hata verir ve eklenmez. Oyunlar onu `AnsekaiSync.register` olarak çağırır.
- `is_registered(path)`: ayarı bir kez okur, sonra yolu arar. Başka bir oyuncunun gönderdiği ad yalnızca burada aranır: listede olmayan bir sahne, içine bakmak için bile yüklenmez.
- `path_of(scene)`: editörün yazabildiği bir `uid://`'yi yola çevirir.
- `_how_to_list(path)`: uyarılardaki, bir sahnenin nasıl ekleneceğini söyleyen cümle.

Room'lar:

- `_process`: her `AnsekaiClient`'ın her room'unu izler, bitenleri bırakır.
- `room_of(client)`: katılınmış en yeni room, yeni bir gövde oraya gider.
- `spawn(sync, room, options)`: kendi gövdesini room'a bildirir. Sahne listede değilse sahne başına bir kez uyarır, çünkü diğerleri onu görmeyecektir.
- `_make(data, room)`: room'un bildirdiği bir nesne. Sunucununki sahnede key'iyle bulunur. Bir oyuncununki, sahnesi listedeyse ve gövdesinin altında bir `AnsekaiSync` varsa o sahneden üretilir. Geri kalan her şey null olarak hatırlanır ve uyarılır, room başına en çok `MAX_MISSING` (16) ad.
- `_gone`, `_authority`, `_corrected`, `_end`, `forget`: nesne gitti, onu şimdi kim tutuyor, bir hareket geri alındı, room bitti, kendi gövdesi ağaçtan çıktı.

### `sync/ansekai_sync.gd` — bir gövdenin altındaki node

`AnsekaiSync`. Dışa açtıkları: `authority` (PLAYER ya da SERVER), `key`, `prefab`, `max_speed`, `step`, `skin`, `delay`, `only_mine`, `client`. `data` kopyalara gider.

- `max_speed`, `step`, `skin` ve gövdenin ilk `CollisionShape3D`'si (`_options`), Ansekai 1.18'e kadar olan bir sunucunun denetlediği değerlerdir. Daha yenileri, sahnenin yolu için oda şablonundaki değerleri alır.
- `register(scene)`: statik, `sync_rooms.gd` içindekinin aynısı.
- `is_mine()`, `is_held()`, `placed(key)`.
- `_process`, kendi ya da tutulan bir gövdenin yerini her karede gönderir ve geri kalanını `_draw` ile çizer. `_correct`, gövdeyi room'un dediği yere koyar ve `corrected` yayar.

### `world/world_export.gd` ve `world/world_upload.gd` — world olarak bir sahne

`AnsekaiWorldExport.export_scene(root)`, durağan çarpışmayı ve sunucunun gövdelerini bir world dosyasına yazar.

`AnsekaiWorldUpload.send(owner, url, game_id, deploy_key, name, file)`, deploy key ile sunucudan bir bilet ister, sonra dosyayı oyunun home'una gönderir. O home'un sayılıp sayılmayacağına `_goes_to(url, home)` karar verir: https bir sunucuda yalnızca https bir home, ve içinde boşluk ya da satır sonu olmayan bir adres. Aksi halde hata `invalid_url` olur. `_call` hiçbir yönlendirmeyi izlemez, key ve dosya yalnızca gönderildikleri yere gider.

### `world/deploy_key.gd` — bu makinedeki deploy key

`read(folder, project)` ve `write(folder, project, key)`, her proje için bir key'i `deploy_keys.cfg` içinde tutar. Godot bir dosyayı yeni bir dosya olarak kaydettiği için, key yazılmadan önce klasör (0700), sonra da dosya (0600) diğer kullanıcılara kapatılır. Windows'ta böyle haklar yoktur, orada kullanıcının klasörü başkalarını dışarıda tutar.

### `plugin.gd` — editör

Autoload'u, **Project › Tools › Ansekai: Export Scene...** menüsünü ve sahne listesinin ayarını (`_add_setting`) ekler. Pencere url'yi, oyun id'sini ve world adını projenin metadata'sında, deploy key'i ise `deploy_key.gd` ile editör ayarlarının yanındaki `ansekai` klasöründe tutar. `_move_key`, 1.4 sürümünün key'ini metadata'dan çıkarır.

### `test/local.gd` — eklentinin kendi başına karar verdikleri

`godot --headless --path demo --script res://test/local.gd`, bir kez `--import` çalıştırdıktan sonra. `ok` ya da başarısız olan adımı yazdırır.

- `scenes`: listede olmayan adlar hiçbir şey üretmez ve yüklemez, uyarılar `MAX_MISSING`'de durur, ayardaki ve kaydedilen bir sahne yerinde bir kopya üretir.
- `addresses`: iyi ve kötü home'larla `_goes_to`.
- `keys`: bir key kendi projesi için geri gelir, dosyayı ve klasörü yalnızca kullanıcısı açar.
- `closing`: altı cevap bekler ve ilkinin işleyicisi client'ı serbest bırakır ya da ağaçtan çıkarır: diğerleri atılır ve başka bir şey olmaz.
- `codes`: betiğin içindeki küçük bir HTTP sunucusu olan `Server` sınıfı, e-postayla gelen kodların beş çağrısına cevap verir. Her birinin ne gönderdiğini, cihazın dilini, yanlış bir kodun oyuncuyu ve oturumu değiştirmediğini, doğrulanan bir e-postanın `player()` değerini değiştirip bir kez `ANSEKAI_UPGRADED` olarak geldiğini, `me()`'nin sunucunun bildiği oyuncuyu sakladığını ve cevap beklerken bir client'ın bitebildiğini denetler. İlk oyuncuda, 1.21 öncesi bir sunucudaki gibi, `verified` yoktur.

## Isıran şeyler

- Liste, birlikte oynanan her derlemede aynı olmalıdır: her istemci bir adı kendi listesinde arar.
- `register` bütün çalışma boyunca geçerlidir ve room bir nesneyi bildirmeden önce gelmelidir; reddedilmiş bir kopya sonradan üretilmez.
- Bir sahnenin yolu, oda şablonundaki adıdır. Sahneyi projede taşımak onu değiştirir.

## Nasıl değiştirilir

1. Yeni bir sahneyi senkron yapmak: gövdesinin altına bir `AnsekaiSync` ekleyin, sahneyi listeleyin, yoluna odanın şablonunda bir şekil ve hız verin.
2. Kopyalar için yeni bir alan: gövde room'a ulaşmadan önce `data` içine koyun.
3. Eklentinin yeni bir ayarı: başlangıç değeriyle `_add_setting` içine ekleyin, eklenti kapalı olabileceği için `ProjectSettings.get_setting` ve bir varsayılanla okuyun.
