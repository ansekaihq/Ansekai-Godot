# godot-demo — bölüm 1: Cube Party demosu ve uçtan uca testleri

## Bu bölüm nedir

Bu, Godot eklentisinin demo projesidir (repo Ansekai-Godot, klasör `SDKs/godot/demo`). Ansekai oyun backend'idir. Tsunagi onun io_uring tabanlı ağ motorudur. Godot eklentisi (`addons/ansekai` içinde, burada ele alınmıyor) Godot'a `AnsekaiClient`, `AnsekaiRoom`, `AnsekaiSync`, `AnsekaiTimeline`, `AnsekaiWorldExport` ve `AnsekaiWorldUpload` sınıflarını verir. Bu demo, onların küçük ama gerçek bir oyunda nasıl kullanıldığını gösterir.

Oyunun adı Cube Party. Her oyuncu tek bir kare arenadaki bir küptür. Sunucu ("room", yani bir node, yani bir oyun sunucusu makinesi üzerinde çalışan oyun oturumu) 6 elmas (gem) bırakır. Bir elmasın üstünde duran ilk küp bir puan alır. Ayrıca room'un hareket ettirdiği bir top vardır ve küpler topu itebilir.

Bu parçada beş dosya var: `cube.gd` (küp), `cubes.luau` (room betiği; Kumi adlı görsel betik aracı tarafından `cubes.kumi.json` dosyasından üretilir), `main.gd` (oyunun tamamı: arena, arayüz, katılma, girdi), `test/e2e.gd` (eklentinin tamamını gerçek bir sunucuya karşı deneyen test) ve `test/party.gd` (demonun kendisini oynayan test). Betiklerin bağlı olduğu `cube.tscn`, `main.tscn`, `test/hero.tscn` ve `project.godot` sahne dosyaları da okundu. Bunların kullandığı Godot tarafı sınıfları `addons/ansekai/...` içinde ve yerel eklentide (native extension) durur; onlar rehberin diğer bölümlerinde.

## Baştan sona nasıl çalışır

```
start Godot -> main.tscn (Main node, main.gd)
  _ready: join group "party", build_world(), build_ui(), make AnsekaiClient
  player clicks Play -> play():
      me() -> guest() if no player -> rooms.list -> (rooms.create) -> make_cube()
      join(room_id) -> signals: state_changed, message, failed, closed, lost, joined
  joined -> send {"kind":"hello","name":...} ; hide card, show HUD
  every physics frame: walk() moves the cube, AnsekaiSync (child of cube) tells the room
  the room (cubes.luau):
      start: makes 6 gems, writes state "gems/<i>"
      join: gives the player a random hue, score 0, name "Cube"
      message "hello": sets the name (max 16 chars)
      tick: reads each player's synced position; on a gem => score+1, new gem place,
            broadcast {kind="pick"}, ansekai.data.increment(player,"gems",1),
            writes state "players/<id>"
  client: on_state() fills gems{} and scores{}; on_message() toasts and bursts
  other players' cubes: AnsekaiSyncRooms makes copies of cube.tscn; cube.gd _process
      colors and names them from main.scores
```

İki test ayrı Godot betikleridir (`extends SceneTree`) ve `godot --headless --script` ile başlatılır. `ok` yazdırıp 0 koduyla çıkarlar, ya da `FAILED <step>: <detail>` yazdırıp 1 koduyla çıkarlar.

## Dosyalar

### `cube.gd` — bir oyuncunun küpü (kendi küpü ya da başkasının kopyası)

`extends CharacterBody3D`. `cube.tscn` sahnesi şunlardan oluşur: bu betiği taşıyan bir `CharacterBody3D`, bir `Shape` (`CollisionShape3D`, 0.5 yukarı kaldırılmış kutu şekli) ve `prefab = "res://cube.tscn"` ile `max_speed = 11.0` ayarlı bir `AnsekaiSync` node'u. `prefab`, sync sisteminin bu küpün diğer oyuncular için çizilecek kopyasında hangi sahneyi örnekleyeceğini (instantiate) söyler; `project.godot` o sahneyi listeler, listede olmayan bir sahne asla üretilmez (bkz. [bölüm 2](part-2.md)). Görünen gövde kodla oluşturulur, böylece sahne çok küçük kalır.

Değişkenler: `hue` (int, -1 = henüz boyanmadı), `label_text` (gösterilen ad), `_last` (zıplama (hop) için önceki karedeki konum), `_clock` (zıplama animasyonu için zaman). `sync`, `@onready var sync: AnsekaiSync = $AnsekaiSync` olarak tanımlıdır.

#### `_ready() -> void`
Görünümü oluşturur. `Body` adlı beyaz bir `BoxMesh` 1x1x1, zeminde dursun diye 0.5 yukarı alınmış, `material_override` olarak bir `StandardMaterial3D` ile (boyama fonksiyonu rengini sonradan değiştirir). x = -0.2 ve 0.2, z = -0.51 konumlarında, ön yüzde iki koyu göz (küçük kutular); çünkü bir Godot node'unun önü -Z'dir. Kafanın üstünde (y 1.55) `Label` adlı bir `Label3D`; billboard modunda (hep kameraya bakar), `no_depth_test` ile duvarların arkasından da görünür. `_last = position` olarak saklanır. Node ağaca girdiğinde Godot çağırır. Hem oyuncunun kendi küpü hem de kopyalar bunu çalıştırır.

#### `paint(to: int) -> void`
Gövde rengini derece cinsinden bir ton (hue) değerinden (0-359) ayarlar. Ton öncekiyle aynıysa hiçbir şey yapmaz (yani her karede çağırmak ucuzdur). `Color.from_hsv(to / 360.0, 0.62, 0.97)` kullanır. Çağıranlar: `main.gd` içinde `on_state` (kendi küpü için) ve burada `_process` (kopyalar için). `Body`'nin var olması gerekir, bu yüzden `_ready` çalışmadan çağrılmamalıdır.

#### `name_it(text: String) -> void`
3B etiket metnini yalnızca değiştiyse ayarlar. Çağıranlar: `main.gd` içinde `make_cube` ("You" yazar) ve burada `_process` (kopyalar gerçek adlarını alır).

#### `_process(delta: float) -> void`
Her karede çalışır. `sync.is_mine()` doğruysa (bu oyuncunun kendi küpüdür) hemen döner: kendi küpü `main.gd` içindeki tuşlarla sürülür. Bir kopya için: `delta`'yı `_clock`'a ekler; `party` grubundaki ilk node'u (Main node'u) bulur; `party.scores.get(sync.owner_id, {})` değerini okur (bu kopyanın sahibi oyuncunun kaydı: ad, puan, ton); kayıt varsa `paint` ve `name_it` çağırır. Sonra bir "hop" (zıplama) yapar: küp önceki kareden beri 0.01'den fazla hareket ettiyse ve `position.y < 0.05` ise (zemindeyse) gövdenin y değeri `0.5 + abs(sin(_clock*14))*0.12` olur, değilse 0.5. `_last` saklanır.
Sınır durumlar: `party` grubunda node yoksa `info` boştur ve hiçbir şey boyanmaz (kopya beyaz ve isimsiz kalır). `info.hue` ve `info.name` mevcut olmalıdır; bunu `main.gd` içindeki `on_state` garanti eder.

### `cubes.luau` — "cubes" şablonunun room betiği

Başlık, dosyanın Kumi tarafından bir graftan (`cubes.kumi.json`) üretildiğini söyler ve kod her kaydedişte yeniden yazılır, bu yüzden bu dosyayı değil graftı değiştirin. Kumi, panelin Luau'ya (room eklentisinin çalıştırdığı güvenli betik dili) derlenen görsel betik aracıdır. Kod node üzerinde room'un içinde çalışır; `ansekai`, room kum havuzunun (sandbox) global API'sidir. `value3`, `key48` gibi yerel adlar üreticinin yaptığı geçici değişkenlerdir (adlarını değiştirmeyin).

Globaller: `players` (tablo: oyuncu id'sinden `{hue, score, name}` kaydına) ve `gems` (tablo: 1..6 indeksinden x, 0.6, z değerli bir `vector`'e).

#### `ansekai.start(function(ctx) ... end)`
Room oluşturulduğunda bir kez çalışır. Boş `players` ve `gems` oluşturur. 1'den 6'ya döner: -17..17 aralığında rastgele x ve z seçer, `vector.create(x, 0.6, z)` değerini `gems[i]` içine koyar ve `"gems/" .. i` room durum anahtarını `ansekai.room.state.set` ile yazar. İstemciler bunları durum değişikliği olarak alır. 17 aralığı elmasları duvarların içinde tutar (arena zemini 40 genişliğinde, duvarlar 20.25'te).

#### `ansekai.on("join", function(ctx, player) ...)`
Bir oyuncu katıldığında: 0-359 arası rastgele bir ton ve `players[player] = {hue, score = 0, name = "Cube"}`. Not: room durumunu kendisi yazmaz. `players/<id>` durum anahtarı tick içinde yazılır, bu yüzden oyuncu istemcilerde bir sonraki tick'te görünür.

#### `ansekai.on("leave", function(ctx, player) ...)`
Oyuncuyu `players` içinden kaldırır ve `"players/<id>"` durum anahtarını siler. İstemciler bunu `change.removed` içinde alır.

#### `ansekai.on("message", function(ctx, player, message) ...)`
İstemcinin `room.send` ile gönderdiği bir mesajı işler. Oyuncu varsa, `message.kind == "hello"` ise ve ad uzunluğu en çok 16 ise ad bir string olarak saklanır. Daha uzun bir ad sessizce yok sayılır (istemci de düzenleme kutusunu 16 ile sınırlar). Diğer mesajlar yok sayılır.

#### `ansekai.tick(function(ctx, seconds) ...)`
Her room tick'inde çalışır. Her oyuncu için: `ansekai.room.sync.position(id)`, oyuncunun senkronize küpünün kabul edilmiş son konumunu verir (yoksa nil). Her elmas için: x ve z üzerindeki yatay mesafenin ikisi de 1.1'in altındaysa ve küpün y değeri 1.6'nın altındaysa oyuncu puan alır: `score + 1`, elmas yeni bir rastgele yere taşınır, yeni yer `gems/<i>` durumuna yazılır, `ansekai.room.broadcast` eski yerin `{kind="pick", by=<player>, gem=<i>, at={x,y,z}}` bilgisini herkese gönderir ve `ansekai.data.increment(player, "gems", 1)` oyuncunun kayıtlı veri sayacı `gems`'e bir ekler (Player Data, room kapandıktan sonra da saklanır). Son olarak `players/<id>` durumu ton, puan ve adla yazılır. Konum sunucunun kabul ettiği konum olduğu için hileci bir oyuncu öylece elmas iddia edemez. Sınır durumlar: iki oyuncu aynı tick'te aynı elmasın üstündeyse: yineleme sırasında ilk olan kazanır, elmas sonra taşınır, böylece ikincisi artık eşleşmez (döngü güncellenmiş `gems` kaydını okur).

### `main.gd` — oyunun tamamı (`main.tscn` içindeki Main node'u)

`extends Node3D`. `main.tscn` şunları içerir: `Arena` (Node3D); içinde `Floor` (40 x 1 x 40 kutu, y -0.5'te) ve `North`/`South` duvarları (41 x 1.6 x 0.5, z -20.25 / 20.25'te) ile `West`/`East` duvarları (0.5 x 1.6 x 41, x -20.25 / 20.25'te), hepsi `StaticBody3D` ve çocuk olarak bir `Shape` ile; ve `Ball`, bir `RigidBody3D` (küre yarıçapı 0.6, zıplama (bounce) 0.4, y 0.6'da) ve çocuk olarak bir `AnsekaiSync` (`authority = 1`, yani SERVER, `key = "ball"`). Export Scene (`AnsekaiWorldExport` aracı) duran gövdeleri room'un "world"ü olarak gönderir: room böylece her hareketi duvarlara karşı denetler ve topu kendisi hareket ettirir.

#### Dışa açılan değişkenler (exports) ve sabitler

- `@export var url` = `"http://127.0.0.1:4000"`: sunucu adresi. `@export var game_key` = yazarın yerel oyununa ait 32 haneli hex anahtar: onu panelin SDK sayfasındaki kendi oyun anahtarınızla değiştirin. `_ready` içinde `url` varsayılan değilse kayıtlı olanın yerine geçer; `game_key` boş değilse kayıtlı olanın yerine geçer.
- `TEMPLATE = "cubes"`: panelde room şablonu adı (`cubes.luau`/`cubes.kumi.json` ile aynı).
- `SPEED = 6.0` m/s yürüme; `JUMP = 7.5`; `GRAVITY = 22.0`; `PUSH = 0.6` topa verilen itme (impulse). Room, `res://cube.tscn`'in zıplama dahil 11 m/s gitmesine izin verir: bunu şablon söyler, Ansekai 1.18'e kadar olan bir sunucuda ise `cube.tscn`'deki `max_speed = 11.0`; yani 6 yatay artı dikey hız bunun altında kalır.
- `SETTINGS = "user://cube-party.cfg"`: `play` bölümü ve `url`, `key`, `name` anahtarlarıyla bir `ConfigFile`. Makinedeki her pencere onu paylaşır.

#### Değişkenler
`ansekai` (AnsekaiClient), `room` (AnsekaiRoom ya da null), `me` (kendi oyuncu id string'i), `cube` (kendi küpü), `gems` (Dictionary: indeks string'inden MeshInstance3D'ye), `scores` (oyuncu id'sinden `{name, score, hue}` kaydına; cube.gd bunu okur), `landed`, `view_yaw`, `view_pitch` (başlangıç -0.45), `clock`, `camera` ve arayüz node'ları: `front` (başlangıç ekranı kapsayıcısı), `url_edit`, `key_edit`, `name_edit`, `play_button`, `status`, `hud`, `board`, `count_label`, `ping_label`, `toasts`, `hint`.

#### `_ready() -> void`
Node'u `party` grubuna ekler (cube.gd onu bu grupla bulur). `build_world()` ve `build_ui()` çağırır. `AnsekaiClient.new()` oluşturur ve çocuk olarak ekler. `ConfigFile`'ı yükler ve üç düzenleme kutusunu doldurur (yukarıdaki kurallara bakın). Komut satırında bir profil adı verilmişse `ansekai.storage_path = "user://ansekai-<profile>.json"` ayarlar, böylece her pencerenin kendi kayıtlı oturumu olur (iki pencere = iki oyuncu).

#### `profile_name() -> String`
`OS.get_cmdline_user_args() + OS.get_cmdline_args()` içinde `--profile=` ile başlayan bir argüman arar ve geri kalanı (`substr(10)` ile kesilir) `validate_filename()` ile güvenli hale getirip döndürür. Yoksa boş string. Onu yalnızca `_ready` çağırır.

#### `colored(color: Color, emission := 0.0) -> StandardMaterial3D`
Verilen renkte, pürüzlülüğü (roughness) 0.45 olan bir malzeme yapar; `emission > 0` ise parlama ekler (`emission_energy_multiplier`). Duvarlar, top, kuleler, elmaslar ve patlama parçaları için kullanılır.

#### `build_world() -> void`
Tüm görselleri kodla oluşturur: `Environment` ile prosedürel bir gökyüzü (filmic tonemap, glow), gölgeli bir `DirectionalLight3D`, 2x2'lik bir görüntüden dama tahtası zemin dokusu (nearest filtre, uv ölçeği 60); sonra `$Arena`'nın her çocuğu için `Shape`'i okur (bir `BoxShape3D` olmalı) ve aynı boyutta bir kutu mesh ekler (zemin dama malzemesini, duvarlar mavi-gri bir malzemeyi alır). Sonra `$Ball`'un çocuğu olarak turuncu malzemeli bir küre mesh (yarıçap 0.6); köşelerde dört renkli kule (yükseklik 4 ile 7, yalnızca süs); ve `Camera3D` (fov 65, 0,14,26'da). Sahnede `Arena`, `Ball` olduğunu ve `Arena`'nın her çocuğunun kutu tipinde bir `Shape`'i bulunduğunu varsayar, yoksa çöker.

#### `make_cube() -> void`
`res://cube.tscn`'i yükler, rastgele bir noktaya yerleştirir (x ve z -8..8 aralığında), ekler ve `name_it("You")` çağırır. Kendi `AnsekaiSync`'i, istemci katıldıktan sonra küpü room'a kaydeder ve küp serbest bırakıldığında (freed) kaydını siler. `play` tarafından `join`'den hemen önce çağrılır.

#### `make_gem() -> MeshInstance3D`
İki eksende 45 derece çevrilmiş (elmas görünümü) 0.5'lik bir kutu, parlak camgöbeği (cyan) parlayan malzemeyle. Çocuk olarak eklenir ve döndürülür. `on_state` tarafından çağrılır.

#### `build_ui() -> void`
Tüm arayüzü kodla bir `CanvasLayer` üzerinde kurar. Başlangıç ekranı (`front`): "Cube Party" başlıklı yuvarlak köşeli koyu bir kart, bir giriş metni, üç düzenleme kutusu (sunucu; `secret = true` ile oyun anahtarı; `max_length = 16` ile ad), `play`'e bağlı Play düğmesi, bir durum etiketi (pembe) ve tuş ipucu. HUD (`hud`, başta gizli): sol üstte `count_label`, `board`, `ping_label` içeren skor paneli; sağ üstte `toasts` kutusu (x kayması -280); altta ortada "Click to look around" yazan bir `hint` etiketi. Fare filtreleri yok sayacak şekilde ayarlanır, böylece oyunu engellemezler.

#### `toast(text: String, color := Color.WHITE) -> void`
`toasts` içine sağa hizalı, çerçeveli bir etiket ekler, ardından bir tween çalıştırır: 2.5 sn bekle, alfayı 0.6 sn'de 0'a indir, sonra `queue_free`. `on_state` (bir oyuncu ayrıldı) ve `on_message` (bir elmas alındı) tarafından çağrılır.

#### `play() -> void` (async, Play düğmesi)
Katılma akışı. Adımlar:
1. Oyun anahtarı boşsa: bir durum mesajı gösterir ve döner.
2. url, anahtar ve adı `SETTINGS`'e kaydeder.
3. `ansekai.url` ve `ansekai.game_key` ayarlanır (yorum, istemcinin ilk çağrıyla oluşturulduğunu söyler, bu yüzden alanlar o zamana kadar geçerlidir). Düğmeyi devre dışı bırakır, durum "Connecting...".
4. `await ansekai.me().done`: `ok` değilse `stop("Can't reach the server: ...")` çağırır. `body.player == null` ise (kayıtlı oturum yok) `await ansekai.guest().done` bir misafir hesabı oluşturur; başarısız olursa oyunun Auth ayarında Guest'i açmayı öneren bir ipucuyla durur.
5. `me = ansekai.player().id`.
6. `ansekai.request("rooms.list", {"template": TEMPLATE})`: `players < maxPlayers` olan ilk room'u seçer. Hiç yoksa (ya da liste alınamadıysa) şablonla `rooms.create` çağırır; başarısız olursa cubes şablonunu eklemeyi öneren bir ipucuyla durur; yoksa `made.body.room.id` kullanılır.
7. `make_cube()`, `room = ansekai.join(room_id)` ve sinyallerin bağlanması: `state_changed` -> `on_state`, `message` -> `on_message`, `failed`/`closed`/`lost` -> bir mesajla `stop(...)`, `joined` -> `on_joined`.
Her ansekai çağrısı bir `done` sinyali olan bir nesne döndürür; onu beklemek (await) `ok`, `body`, `error`, `status` içeren bir sonuç dictionary'si verir.
Yarış durumu (race): Play'e iki kez basmak `play_button.disabled = true` ile engellenir.

#### `on_joined(_info, _players) -> void`
Room'a `{"kind":"hello","name": chosen or "Cube"}` gönderir (Luau `message` işleyicisine), başlangıç kartını gizler, HUD'u gösterir, durumu temizler.

#### `stop(why: String) -> void`
Bir hata ya da kapanıştan sonra oyundan çıkmanın tek yeri. `why` metnini gösterir, Play'i yeniden etkinleştirir, başlangıç kartını gösterir, HUD'u gizler, `room = null` yapar, fareyi görünür kılar, küpü ve tüm elmas node'larını serbest bırakır, `gems` ve `scores`'u temizler. (`room.leave()` çağırmaz; room null yapılarak bırakılır. Belirsiz: room nesnesinin bırakıldığında kendini serbest bırakıp bırakmadığı; kod bunu elle yapmıyor.)

#### `on_state(change: Dictionary) -> void`
`state_changed` işleyicisi. `change.set` anahtardan değere bir dictionary'dir; `change.removed` anahtarların bir listesidir. `gems/<i>` anahtarları: yeniyse elmas node'unu oluşturur ve konumunu ayarlar (değer, Luau vector'ünden gelen bir Vector3'tür). `players/<id>` anahtarları: `scores[id]`'yi saklar; kendi id'si için ayrıca kendi küpünü boyar. Kaldırılan `players/<id>`: "<name> left" toast'u (kendisi için değil) ve `scores`'tan silme. Son olarak `update_board()`. Diğer anahtarlar yok sayılır.

#### `on_message(data) -> void`
`message` işleyicisi (room'dan gelen yayınlar). Yalnızca `kind == "pick"` olan bir Dictionary. Kimin aldığını oluşturur ("You", `scores` içindeki ad ya da "A cube"), kendi oyuncusu için camgöbeği toast gösterir, `data.at` konumunda bir `burst` yapar ve kendi oyuncusu aldıysa kendi küp gövdesini ezip büyütür (ölçek 1.35 ve geri).

#### `burst(at: Vector3) -> void`
On küçük parlayan küp, 0.5 sn boyunca rastgele yukarı yönlere saçılır (paralel tween, sıfıra küçülme), sonra `queue_free`.

#### `update_board() -> void`
`scores`'u puana göre azalan sıralar ve ilk 6'yı "N. name   score" satırları olarak (kendisi "(you)" ile işaretli) `board`'a, "N cube(s) in the arena" metnini `count_label`'a yazar.

#### `_unhandled_input(event: InputEvent) -> void`
Yalnızca `room != null` iken. Fare tıklaması fareyi yakalar; Esc serbest bırakır; fare yakalıyken hareket `view_yaw`'ı (x * 0.005) ve `view_pitch`'i (-1.2 ile -0.1 arasında sınırlı) değiştirir.

#### `_process(delta: float) -> void`
`clock`'a ekler. Ping etiketini milisaniye olarak gösterir: `room.ping()` 1000 ile çarpılır ve yuvarlanır (`"%d ms"`), yani `ping()` saniye cinsindendir; negatif değer bilinmiyor demektir ve etiket boş olur. Her elması döndürür ve aşağı yukarı sallar. Room içindeyken ve fare yakalı değilken "click to look around" ipucunu gösterir. `follow(delta)` çağırır.

#### `_physics_process(delta: float) -> void`
Room içindeyse ve bir küp varsa `walk(delta)`.

#### `walk(delta: float) -> void`
W/A/S/D'yi fiziksel tuşlarla okur, `view_yaw`'a göre bir yön oluşturur (ileri `(-sin yaw, 0, -cos yaw)`), yatay hızı `direction * SPEED` yapar, küpü gittiği yöne `lerp_angle` ile çevirir, Space ile yalnızca `is_on_floor()` iken zıplar (velocity.y = `JUMP`, `landed = false`), yerçekimini uygular, `move_and_slide()`. Sonra her kayma çarpışması için, çarpılan nesne bir `RigidBody3D` ise (top) `-normal * PUSH` itmesi uygular. Yorum, room'un topu bir süre iten oyuncuya verdiğini söyler. Küp zıplamadan sonra yere indiğinde bir ezilme (squash) tween'i oynar. Duvarlar küpü burada durdurur (sahnede oldukları için) ve room'da da durdurur (dışa aktarılan world).

#### `follow(delta: float) -> void`
Üçüncü şahıs kamerası: hedef küp artı 0.6 yukarıdır; kamera yaw/pitch boyunca 8 m arkada durur ve ona doğru lerp ile yaklaşır (faktör `min(1, delta*8)`), sonra `look_at(target)`. Oynamadan önce (`room == null` ya da küp yok) arenanın çevresinde 26 yarıçapında, 14 yükseklikte yavaşça dönerek orijine bakar.

### `test/e2e.gd` — eklenti, gerçek bir sunucuya karşı

`extends SceneTree`. Çalıştırma: `godot --headless --path SDKs/godot/demo --script res://test/e2e.gd -- <url> <game key> <template> [<game id> <deploy key> <template with a world> <template with a ball>]`. Backend'in uçtan uca testleri bunu çalıştırır. İlk üç argüman zorunludur; sonraki dört isteğe bağlıdır ve world testlerini açar (exported+synced için 3 argüman gerekir, held için 4). Çıktı: `ok` + çıkış 0, ya da `FAILED step: detail` + çıkış 1.

#### `fail(step: String, detail = "") -> void`
Hata satırını yazdırır ve `quit(1)` çağırır. Çağıranlar bundan sonra `return` eder.

#### `_initialize() -> void`
Godot, SceneTree başladığında çağırır. `Engine.max_fps = 60` ayarlar (senkronize gövde hareketleri karede bir gider), `url = args[0]`, `game_key = args[1]`, `storage_path = ""` (oturum dosyası yok, her çalıştırmada yeni misafir), `threads = 2` ile bir `AnsekaiClient` oluşturur ve `root`'a ekler. `AnsekaiClient.version()`'ın boş olmadığını ve `threads == 2` olduğunu denetler. Sonra `run(args[2], args.slice(3))`. Beklenmez (await edilmez), `run` bir coroutine'dir.

#### `run(template: String, worlds: Array) -> void` (async)
Ana betik, sırasıyla:
1. Herhangi bir girişten önce `me()` ok olmalı ve `body.player == null` olmalı.
2. `session_changed` bağlanır, `guest()` çağrılır, `player()`'ın eşleştiği denetlenir, sonra `ANSEKAI_SIGNED_IN` nedeninin duyulduğu denetlenir. E-postayla gelen kodların çağrıları oturum yokken `not_signed_in`, bir misafir için `no_email`, kimsenin vermediği bir ticket için `code_expired` cevabını alır; `forgot_password` ise `mail_off` alır, çünkü testin oyununda mail hesabı yoktur.
3. İçerik (Content): `load_content("tr_TR")` dil olarak `"tr"` verir; `text("menu.play") == "Oyna"`; `{price}` içeren metin şablonları dolar (`"50 altına al"`); varsayılan metne geri dönüş (fallback); `config("shop.gems", 0) == 120`; float varsayılanlı `config` bir float döndürür; yanlış tip varsayılana düşer. (Test, oyunun bu içeriğinin test kurulumu tarafından yayımlanmış olmasını bekler.)
4. Player Data: `data.set` içinde bir Vector3 ile; `data.get` bir Vector3 geri verir ve tam sayılar int olarak döner. Eksik bir anahtar `"key_not_found"` hatası verir, durum 404.
5. Realtime: `subscribe("godot")`, `godot/one` üzerinde `realtime.set` = 7, `changed` sinyali için en çok 300 kare bekler, `feed.stop()`.
6. Dosyalar (Files): `index % 251` değerlerinden 70000 bayt, `upload`, bütün `download`, `download(id, 10, 5)` (ofset 10, uzunluk 5, `bytes.slice(10, 15)`'e eşit), `user://godot.copy` dosyasına `download_file`.
7. İptal (Cancel): `upload` sonra `ansekai.cancel(call)`: sonuç hatası `"aborted"` olmalı.
8. Room: `find_match(template)`, `join`, `joined` ve bir durum değişikliği için bekler (600 kare). `AnsekaiTimeline.create(2)`, iki `push` ve `sample(10.5)` ortada `[2, 1]` vermeli. `room.time() - room.render_time()` yaklaşık 0.1 olmalı ve `protocol()` boş olmamalı. İçinde Vector3 olan `room.send(...)` ok olmalı. `room.leave()`.
9. 3+ world argümanı varsa: `exported(worlds[0], worlds[1])`, sonra `synced(worlds[2])`. 4+ varsa: `held(worlds[3])`. Sonra `print("ok")`, `quit(0)`.
Parametre eşlemesi: `worlds` şudur: `[game id, deploy key, template with a world, template with a ball]`. Not: `exported`, `worlds[0], worlds[1]` ile ve `synced`, `worlds[2]` ile çağrılır; başlıktaki kullanım satırı da böyle der.

#### `exported(game_id, deploy_key) -> bool` (async)
Kodla bir sahne kurar: StaticBody3D `Floor` (60x1x60, y -0.5'te), `Wall` (1x6x20, x 5'te), `Hidden` (`ansekai_ignore` grubunda, yani atlanır), bir hero sahnesi (`test/hero.tscn`, bir CharacterBody3D, world'ün dışında bırakılmalı) ve bir sunucu topu. `AnsekaiWorldExport.export_scene(scene, "Arena")` çağırır ve `bodies == 2`, `objects == 1`, `keys_given == 1` olmasını ve topun 12 karakterlik bir anahtar almasını bekler. Dosya baytlarını ayrıştırır: başlıkta ofset 8'de JSON uzunluğunu veren bir u32 vardır, JSON 12. bayttan başlar; ilk nesne aynı anahtara sahip olmalı, `motion == "dynamic"`, `shape.type == "sphere"`. Sonra `AnsekaiWorldUpload.send(root, url, game_id, deploy_key, "Godot Arena", bytes)` ok olmalı, `version == 1`, `world.bodies == 2`, `world.engine == "godot"`. Yanlış deploy anahtarıyla (`ansekai_dk_wrong`) ikinci bir yükleme 401 durumuyla başarısız olmalı. Sahneyi serbest bırakır. Not: `version == 1`, oyunda o adla daha önce bir world olmaması gerektiği anlamına gelir.

#### `synced(template) -> bool` (async)
Bir world'ü olan tek room'da iki oyuncu. Misafir olarak ikinci bir `AnsekaiClient` (`other`) oluşturur, `rooms.create` ile bir room yaratır, ikisi de katılır (`until` ile bekler). Çağrılar: `mine.sync_spawn({prefab:"Crate", data, shape:"box", size, center})`; diğeri onu `sync_objects()` içinde aynı prefab/data ve bir Quaternion `rotation` ile görmeli; `sync_despawn` onu diğeri için kaldırır. Sonra `AnsekaiSync.register("res://test/hero.tscn")` ve bir hero (`hero.tscn`, `max_speed = 6`), `sync.client = ansekai` ve "Godot" data adıyla: kopyası diğer istemci için görünmeli (ağaçta hero olmayan bir CharacterBody3D), `is_mine()` false olmalı, data adı korunmalı. Hero'yu 4.5 m/s ile x = 4'e yürütür (duvarın yakın yüzü 4.5'te) ve kopya 0.05 içinde onu izlemeli. Sonra x = 7'ye doğru (duvarın içinden) 6 m/s ile 2 sn yürür: `sync.corrected` tetiklenmeli ve hero x < 4.5'te olmalı (room onu geri koyar). Bu 2 sn sonra `corrected` tetiklenmediyse, hero room'a düzeltme için zaman vermek üzere en çok 5 sn daha hareketsiz durur (hızı 0 olan bir `walk`). Son olarak `hero.free()` ve kopya kaybolmalı.

#### `ball_scene(key: String, at: Vector3) -> RigidBody3D`
Küreli (yarıçap 0.5) `Ball` adlı bir `RigidBody3D` ve `authority = AnsekaiSync.Authority.SERVER`, verilen anahtar ve `client = ansekai` ile `AnsekaiSync` adlı bir `AnsekaiSync` yapar. `exported` (boş anahtar, yani bir tane üretilir) ve `held` tarafından kullanılır.

#### `held(template) -> bool` (async)
Sahnenin topu room'un topudur. Topu ekler (anahtar "ball"), bir room yaratır, katılır, sync nesnesi bulunana kadar bekler. Top dondurulmuş olmalı (room onu çizer) ve tutulmuyor olmalı. x -3'te bir hero ekler, `sync.is_held()` olana kadar (en çok 6 sn) topa doğru yürütür: bir dokunuş topu bu oyuncuya verir ve top dondurulmuş değildir. Sonra x -4'e yürür ve sunucunun onu geri almasını en çok 5 sn bekler (yorum, son dokunuştan bir saniye sonra der). Hero'yu serbest bırakır ve ayrılır.

#### `walk(hero, to, speed, seconds) -> bool` (async)
`hero.global_position.x` değerini `to` yönünde `speed` m/s ile gerçek zamanla `seconds` süre boyunca hareket ettirir (her karede geçen gerçek süreyle), `corrected` sinyali tetiklenirse erken durur. Kendi işleyicisini bağlar ve ayırır. Her zaman true döner.

#### `until(condition: Callable, seconds := 20.0) -> bool` (async)
Callable true olana kadar kare kare bekler; zaman aşımından (varsayılan 20 sn) sonra false.

### `test/party.gd` — Cube Party'yi gerçek bir sunucuya karşı oynar

`extends SceneTree`. İki mod:
- `godot --headless --path SDKs/godot/demo --script res://test/party.gd -- export <url> <game id> <deploy key>`
- `... -- play <url> <game key>`
Backend'in uçtan uca testleri bunu iki kez çalıştırır.

#### `fail(step, detail)` ve `until(condition, seconds := 20.0)`
`e2e.gd` içindekilerle aynı.

#### `_initialize() -> void`
Kullanıcı argümanlarını okur, `Engine.max_fps = 60` ayarlar; `args[0] == "export"` ise `export_arena(args[1..3])` çağırır, başka her durumda `play(args[1], args[2])`.

#### `export_arena(url, game_id, deploy_key) -> void` (async)
`main.tscn`'i örnekler, `AnsekaiWorldExport.export_scene(scene, "main.tscn")` çalıştırır, serbest bırakır. Tam 5 gövde (zemin ve 4 duvar), 1 nesne (top), 0 verilen anahtar bekler (topun zaten `"ball"` anahtarı var). Onu `AnsekaiWorldUpload.send` ile "Cube Arena" world'ü olarak yükler, `world <id>` yazdırır (çağıran bu id'yi okur) ve `ok`.

#### `play(url, game_key) -> void` (async)
`main.tscn`'i örnekler, `url` ve `game_key` ayarlar, onu geçerli sahne olarak ekler, bir kare bekler, `main.ansekai.storage_path = ""` ayarlar (yeni misafir) ve `main.play()` çağırır. Room'a katılana, 6 elmas ve kendi puan kaydı olana kadar bekler. Küpün ve topun `sync_object` değerleri 0 olmayana kadar bekler. Küpü "1" numaralı elmasın üstüne yürütür ve `score >= 1` için en çok 5 sn bekler. x = 23'e doğru yürür ve küpün x <= 19.75'te olduğunu denetler. Not: yardımcı `walk`, `position`'ı doğrudan ayarlar, bu yerel duvarlarla çarpışmaz; yani burada 19.75'teki bir küp büyük olasılıkla room'un onu geri koymasıdır (belirsiz: test bu adımda `corrected`'i denetlemiyor ve 19.75 sayısının nereden geldiği kodda açıklanmıyor). Sonra `main.cube.position.x = 24.0` değerini hemen ayarlar (bir hileci gibi) ve 5 sn içinde `corrected` sinyalini ve küpün x <= 19.75'e geri dönmesini bekler. `ok` yazdırır.
Not: bu test konumu doğrudan ayarlar (fizik tuşları yok); `main.gd` içindeki `walk` kullanılmaz. Kendi `walk(cube, to, stop)` fonksiyonu `position`'ı `move_and_slide` ile değil `move_toward` ile hareket ettirir.

#### `walk(cube, to, stop) -> void` (async)
Küpü her fizik karesinde 6 m/s ile `move_toward` kullanarak en çok 10 sn boyunca, hedefe yaklaşana ya da `stop` true olana kadar hareket ettirir.

### Demo klasöründeki diğer dosyalar (bağlam için okundu)
- `cubes.kumi.json` — `cubes.luau`'nun Kumi graf kaynağı (`start`, `forRange`, `room.state.set`... gibi node'lar).
- `cube.tscn`, `main.tscn`, `test/hero.tscn` — yukarıda anlatılan sahneler. Hero, kapsül (yarıçap 0.4, yükseklik 1.8) olan bir CharacterBody3D ve `max_speed = 6.0` olan bir `AnsekaiSync`'tir.
- `project.godot` — ad "Ansekai Demo", ana sahne `res://main.tscn`, Godot 4.7 özellik bayrağı ve `res://cube.tscn` içeren `ansekai/sync/scenes`: kopyaların üretildiği sahneler.
- `addons/ansekai/` — demonun kullandığı eklenti kopyası (rehberin ayrı bölümleri).
- `*.uid` dosyaları — Godot id'leri, elle düzenlenmez.

## Ayarlar, sabitler ve sınırlar

| Ad | Değer | Anlamı |
|---|---|---|
| `TEMPLATE` | `"cubes"` | panelde room şablonu |
| `SPEED` | 6.0 | yürüme hızı m/s |
| `JUMP` | 7.5 | zıplama hızı |
| `GRAVITY` | 22.0 | yerçekimi |
| `PUSH` | 0.6 | topa verilen itme |
| `SETTINGS` | `user://cube-party.cfg` | kayıtlı url, anahtar, ad |
| `max_speed` (cube.tscn) | 11.0 | Ansekai 1.18'e kadar olan bir room'un bir küpe izin verdiği en yüksek hız, daha yenilerinde bunu şablon söyler |
| `max_speed` (hero.tscn) | 6.0 | test hero'su için aynısı |
| ad sınırı | 16 | `name_edit.max_length` içinde ve Luau `message` işleyicisinde |
| elmaslar | 6, x/z -17..17, y 0.6 | `cubes.luau` içinde |
| elmas alma | dx, dz < 1.1 ve y < 1.6 | tick içinde |
| arena | zemin 40x40, duvarlar +-20.25'te | `main.tscn`; `party.gd` küpün x <= 19.75'te olmasını bekler |
| varsayılan url | `http://127.0.0.1:4000` | `main.gd` |
| skor tablosu satırı | 6 | `update_board` |
| toast | 2.5 sn sonra 0.6 sn solma | `toast` |
| test zaman aşımları | `until` içinde varsayılan 20 sn, katılma için 600 kare, realtime için 300 kare | testler |
| yükleme testi boyutu | 70000 bayt | `e2e.gd` |

## Isıran şeyler (dikkat edilecekler)

- `cubes.luau` üretilmiştir. Asla düzenlemeyin; Kumi graftını (`cubes.kumi.json`) düzenleyin ve yeniden kaydedin.
- `main.gd` içindeki varsayılan `game_key` yazarın yerel oyun anahtarıdır; sizin sunucunuzda çalışmaz. Onu değiştirin ya da kayıtlı veya yazılmış olan kullanılsın diye boşaltın.
- Main node'unda `url` varsayılanda bırakılırsa kayıtlı url onun yerine geçer; değiştirilirse node kazanır.
- `cube.gd`, `party` grubunda `scores` dictionary'si olan `Main` node'una ihtiyaç duyar; o olmadan kopyalar beyaz kalır.
- Bir `Arena` çocuğunun `BoxShape3D` tipinde `Shape` çocuğu yoksa `build_world` çöker.
- Duvarlar iki kez vardır: yerelde sahnede (küpü durdurur) ve Export Scene ile room'da (room'un denetimi). Birini değiştirirseniz world'ü yeniden yükleyin.
- Sunucu şablonu `cubes` panelde bulunmalı (`cubes.luau`'nun kopyası) ve Guest girişi açık olmalı, yoksa `play` bir ipucuyla durur.
- Elmas konumları Luau `vector` olarak yazılır; istemci bunları `Vector3` olarak alır (`on_state`, `value`'yu doğrudan konum olarak kullanır).
- Room'un izin verdiği hız, yürüme hızı artı zıplama hızının üstünde kalmalıdır, yoksa room küpü geri koyar. Bu hız odanın şablonundadır, `max_speed` yalnızca Ansekai 1.18'e kadar olan sunucularda geçerlidir.
- `stop` küpü serbest bırakır; `AnsekaiSync` çocuğu onu room'dan kaldırır.
- Yeni bir senkron sahne proje ayarlarında listelenmeli ya da kaydedilmelidir (register), yoksa diğer oyuncular hiçbir şey görmez ve log uyarır.
- Testler: `e2e.gd`, oyunda test içeriğinin yayımlanmış olmasını gerektirir (tr metinleri, `shop.gems = 120`); `exported`, world sürümünün 1 olmasını bekler (yeni bir oyun). `party.gd play`, oyunda Cube Arena world'ünün ve cubes şablonunun bulunmasını bekler.
- `fail()` yalnızca çıkar; çağıranlar hemen ardından `return` etmelidir, yoksa test devam eder.
- Kare tabanlı beklemeler `Engine.max_fps = 60`'a bağlıdır; daha yavaş çalışmak zaman aşımına yol açabilir.

## Nasıl değiştirilir

1. Yeni bir elmas kuralı ya da yeni bir puan kaynağı eklemek için: panelde Kumi graftı `cubes.kumi.json`'u değiştirin, `cubes.luau`'yu yeniden üretmek için kaydedin; yeni bir durum anahtarı yazıyorsa onu `main.gd` içinde `on_state`'te okuyun.
2. Küpleri hızlandırmak için: `main.gd` içinde `SPEED`'i ve odanın şablonunda `res://cube.tscn`'in hızını yükseltin (hız artı zıplamanın üstünde kalsın), Ansekai 1.18'e kadar olan sunucular için `cube.tscn` içindeki `max_speed`'i de.
3. Arena boyutunu değiştirmek için: `main.tscn` içindeki şekilleri düzenleyin, world'ü yeniden dışa aktarın (`AnsekaiWorldExport.export_scene`, yükleme), graftaki elmas aralığını, `build_world` içindeki köşe kulelerini ve `test/party.gd` içindeki `19.75` denetimlerini değiştirin.
4. Eklenti testine yeni bir test adımı eklemek için: `test/e2e.gd` içinde `run`'a, hatada `return fail(...)` ile biten bir blok ekleyin; world testleri için `held` gibi bir fonksiyon ekleyin ve onu `worlds.size()` denetimlerinden çağırın.
5. HUD'da daha fazla şey göstermek için: node'u `build_ui` içine ekleyin, `update_board` ya da `_process` içinde doldurun.
