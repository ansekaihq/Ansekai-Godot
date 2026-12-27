# godot-src — bölüm 1: GDExtension kaynakları ve derleme betikleri

## Bu bölüm nedir

Ansekai bir oyun backend'idir (hesaplar, veri, odalar, dosyalar, içerik). Bu bölüm Ansekai'nin Godot eklentisidir. Eklenti bir GDExtension'dır: Godot'un açılışta yüklediği ve motora yeni sınıflar ekleyen yerel (native) bir paylaşımlı kütüphanedir (`.so`, `.dll`, `.dylib`). Sınıflar C++ ile godot-cpp kullanılarak yazılmıştır (godot-cpp, Godot'un resmi C++ bağlayıcılarıdır, yani bindings).

Eklenti sunucuyla kendi başına konuşmaz. Native SDK'yı sarmalar (Ansekai-Native deposundaki C kütüphanesi, başlık dosyası `ansekai/ansekai.h`). Native SDK eklentinin içine statik kütüphane olarak derlenir, böylece her platform tek bir dosya ile gelir. Eklenti yalnızca Godot tarafını yapar: Godot değerlerini JSON'a ve geri çevirir, callback'leri (geri çağrı) sinyallere dönüştürür ve SDK poll'unu karede bir kez çalıştırır.

Burada kullanılan kelimeler:
- **Ansekai**: oyun backend'i (sunucu ve panel).
- **Tsunagi**: sunucunun io_uring ağ motoru. Bu bölümde kullanılmaz.
- **room (oda)**: sunucuda kendi kodu, durumu ve oyuncuları olan canlı bir maç.
- **plugin (sunucu tarafı)**: bir odadaki Luau kodu; burada yalnızca "odanın kodu" denir.
- **sync (eşitleme)**: AnsekaiSync, hareketli nesnelerin oyuncular arasında isteğe bağlı eşitlenmesi; sunucu kontrolleriyle birlikte (hile önleme, anti-cheat).
- **world (dünya)**: sunucunun hareketleri denetlemek için kullandığı statik sahne (duvarlar, zemin).
- **Realtime Database (RTDB)**: değerlerden oluşan bir ağaç; bir abonelik (subscription) bir yoldaki (path) değişiklikleri dinler.
- **handle (tanıtıcı)**: native SDK'nın bir oda veya abonelik için verdiği sayı.
- **poll**: SDK olayları kuyruğa alır; `ansekai_poll` callback'leri çağıran iş parçacığında (thread) çalıştırır.

Bu bölümdeki dosyalar: iki derleme dosyası (`CMakeLists.txt`, `build-macos.sh`) ve kaynaklar `register_types.cpp`, `client.*`, `request.*`, `room.*`, `subscription.*`, `timeline.*`, `wire.*`. Bağlayıcı (linker) dışa aktarım listeleri `src/exports.map` ve `src/exports.txt` CMake tarafından kullanılır ama bu parçada yoktur (yalnızca `ansekai_library_init` dışa aktarırlar).

## Baştan sona nasıl çalışır

```
Godot starts
  -> loads libansekai...  -> calls ansekai_library_init (register_types.cpp)
  -> registers AnsekaiRequest, AnsekaiRoom, AnsekaiSubscription, AnsekaiTimeline, AnsekaiClient

Game scene has an AnsekaiClient node (url, game_key set)
  _ready()   -> joins group "ansekai_clients", enables processing
  guest()    -> request("auth.guest") -> begin() -> native() makes the SDK client (once)
             -> ansekai_call(...) returns an id, request object is returned
  _process() -> ansekai_poll(client_) every frame
             -> SDK calls on_done on the main thread
             -> AnsekaiRequest::result_of builds a Dictionary
             -> request->finish() emits "done"  ->  `await request.done` continues
  join(room)   -> ansekai_join -> AnsekaiRoom::on_event -> signals (joined, message, state_changed, ...)
  subscribe(p) -> ansekai_subscribe -> AnsekaiSubscription::on_change -> signal "changed"
  _exit_tree() / destructor -> close(): detach rooms and subscriptions, ansekai_destroy, free pending calls
```

Veri yönü: Godot Variant -> `wire::out` (Vector3, `{"$v":[x,y,z]}` olur) -> JSON metni -> SDK. SDK JSON metni -> `wire::in` (tam sayı değerli float'lar int olur, `{"$v":[..]}` Vector3 olur) -> Variant.

Her şey ana iş parçacığında (main thread) çalışır, çünkü SDK callback'leri yalnızca `ansekai_poll` içinde çağrılır ve bunu node `_process` içinden çağırır.

## Dosyalar

### `Ansekai/SDKs/godot/CMakeLists.txt` — paylaşımlı kütüphaneyi derler

Proje `ansekai_godot` (C ve C++, CMake 3.24 veya daha yeni). godot-cpp'yi indirir, native SDK'yı bulur ya da indirir, tek bir paylaşımlı kütüphane derler ve onu demo projesine koyar.

#### `CMAKE_POLICY_DEFAULT_CMP0091 NEW`
Visual Studio C çalışma zamanı (runtime) seçim kipini belirler; böylece godot-cpp ve Mbed TLS (eski bir CMake ister) aynı çalışma zamanını kullanır.

#### `godot_cpp` (FetchContent)
godot-cpp'yi GitHub'dan `godot-4.5-stable` etiketinin (tag) commit'iyle alır. Bir etiket yer değiştirebilir, bir commit değiştiremez; commit bütün geçmişi ister, bu yüzden klon sığ (shallow) değildir. Yorum satırı, 4.5 üzerinde derlenen bir eklentinin 4.5 ve sonraki Godot sürümlerinde çalıştığını söyler. `GODOTCPP_SYSTEM_HEADERS` zorla ON yapılır, böylece godot-cpp başlıklarının uyarıları görünmez.

#### Native SDK seçenekleri
- `ANSEKAI_SHARED` zorla OFF: SDK statiktir, eklentinin içindedir.
- `ANSEKAI_EXAMPLES` zorla OFF: örnek program yoktur.
- `ANSEKAI_NATIVE_DIR` (yol türünde cache değişkeni, varsayılan boş): Ansekai-Native'in bir checkout'u. Boşsa ve bu klasörün yanında `../native/CMakeLists.txt` varsa o kullanılır.
- `ANSEKAI_NATIVE_REF` (varsayılanı bir commit, sürümü yorumda yazar): yerel checkout bulunamazsa `https://github.com/ansekaihq/Ansekai-Native` adresinden alınan commit. Workflow da aynı satırı okur, yani native SDK'yı yükseltmek buradaki tek değişikliktir.
Hiçbir dizin bilinmiyorsa `FetchContent` kullanılır; aksi halde `add_subdirectory(${ANSEKAI_NATIVE_DIR} native)` çalışır.

#### Hedef `ansekai_godot`
Yedi .cpp dosyasından (`register_types`, `client`, `request`, `room`, `subscription`, `timeline`, `wire`) oluşan SHARED kütüphane. `src` özel (private) include dizinidir. `godot-cpp` ve `ansekai` ile özel olarak bağlanır. Özellikler: C++17, uzantı yok, gizli sembol görünürlüğü, PIC, önek `lib`, çıktı adı `ansekai` artı godot-cpp son eki (platform, hedef, mimari), çıktı dizini `demo/addons/ansekai/bin` (`$<1:...>` hilesi, çok yapılandırmalı üreteçlerin bir config alt klasörü eklemesini engeller).

#### Dışa aktarım kısıtı
Kütüphaneden yalnızca Godot'un çağırdığı giriş noktası çıkar, çünkü Godot'un kendi Mbed TLS'i vardır ve eklentinin içindekiyle çakışmamalıdır. Apple'da: son ek `.dylib` ve `-exported_symbols_list src/exports.txt`. Windows dışındaki diğer sistemlerde: `--version-script=src/exports.map`. Windows'ta burada hiçbir şey eklenmez (belirsiz: Windows'ta sembollerin nasıl gizlendiği; bu dosyada ayarlanan tek şey gizli görünürlük ön ayarıdır ve `GDE_EXPORT` giriş noktasını işaretler).

#### Uyarılar
GNU veya Clang'da bu hedef için `-Wall -Wextra`.

### `Ansekai/SDKs/godot/build-macos.sh` — evrensel (universal) Mac kütüphanesi derler

Bash betiği (`set -euo pipefail`). Eklentiyi Apple Silicon ve Intel için tek dosyada derler. Xcode, CMake ve Ninja gerekir (`brew install cmake ninja`).

Sırayla adımlar:
1. Betik klasörünü bul (`root`). Xcode yolu `XCODE_DEVELOPER` ya da `/Applications/Xcode.app/Contents/Developer`'dır.
2. `clang` ve `sdk` değerlerini Xcode içindeki tam yol ile ayarla, çünkü Command Line Tools bağlayıcısı kendi SDK'sından eski olabilir. Biri yoksa bir mesaj yazdırıp 1 koduyla çık.
3. `unset SDKROOT`, `DEVELOPER_DIR` değişkenini export et, derleyiciyi, SDK'yı ve clang sürümünü yazdır.
4. `template_debug` ve `template_release` hedeflerinin her biri için: `build/macos-<target>` içindeki önbelleğe alınmış `CMakeCache.txt` ve `CMakeFiles` öğelerini sil (başarısız bir configure, bulduğu derleyiciyi hatırlamaya devam ederdi), cmake'i Ninja, Release türü, bu derleyiciler, SDK sysroot olarak, mimariler `arm64;x86_64`, dağıtım hedefi (deployment target) 11.0 ve `GODOTCPP_TARGET=<target>` ile çalıştır; sonra `cmake --build`.
5. Demo `addons/ansekai/bin` klasörünü `ls -la` ile listele.
Not: `-DCMAKE_CXX_COMPILER="$clang++"` ifadesinde `clang++` adında bir değişken yoktur. Bash `$clang` değişkenini okur, ardından düz metin `++` gelir; yani C++ derleyici yolu clang yoluna `++` eklenmiş halidir (`.../usr/bin/clang++`). Betik bu dosyanın var olduğunu kontrol etmez (belirsiz: normalde Xcode araç zincirinde `clang`'ın yanında durur).

### `Ansekai/SDKs/godot/src/register_types.cpp` — giriş noktası ve sınıf kaydı

#### `initialize(level)` (özel, anonim namespace)
Godot tarafından her başlatma seviyesi için çağrılır. Seviye `MODULE_INITIALIZATION_LEVEL_SCENE` değilse hiçbir şey yapmaz. Sahne seviyesinde şu sırayla `GDREGISTER_CLASS` ile kaydeder: `AnsekaiRequest`, `AnsekaiRoom`, `AnsekaiSubscription`, `AnsekaiTimeline`, `AnsekaiClient`. Önce yardımcı sınıflar, en son client.

#### `terminate(level)` (özel)
Boştur. Kapanışta temizlenecek bir şey yok.

#### `ansekai_library_init(get_proc_address, library, initialization)` (extern "C", `GDE_EXPORT`)
Dışa aktarılan tek sembol. Adı `ansekai.gdextension` içindeki `entry_symbol` ile aynı olmalıdır (bu dosya bu parçada yok; demo klasöründe durur). Bir godot-cpp `InitObject` oluşturur, `initialize` ve `terminate` işlevlerini kaydeder, minimum seviyeyi SCENE yapar ve `init.init()` döndürür (başarıda true).

### `Ansekai/SDKs/godot/src/wire.hpp` — JSON dönüşümünü bildirir

`ansekai_godot` namespace'i; `to_json(Variant) -> String` ve `from_json(const char*) -> Variant`. Yorum: Vector3, `{"$v": [x, y, z]}` olarak gider ve Vector3 olarak geri gelir; JSON sayıları Godot'ta her yerde olduğu gibi float gelir, tam sayı değerli olan int olur.

### `Ansekai/SDKs/godot/src/wire.cpp` — Godot değerlerinden SDK JSON'una ve geri

client, request, room ve subscription tarafından kullanılır. Durumu (state) yoktur.

#### `numbers(x, y, z)` (özel)
Üç float'tan oluşan bir Array üretir. `$v` sarmalayıcısını (wrapper) kurmak için kullanılır.

#### `out(value)` (özel)
Bir Variant'ı JSON yazıcısının işleyebileceği bir biçime derin kopyalar. Vector3 ve Vector3i, `{"$v":[x,y,z]}` olur. Vector2, `{"$v":[x,y,0]}` olur (yani Vector3 olarak geri döner, z tür olarak kaybolur). Dictionary'ler anahtarları String'e çevrilerek kopyalanır (String olmayan anahtarlar metne dönüştürülür). Array'ler özyinelemeli (recursive) kopyalanır. Geri kalan her şey olduğu gibi döndürülür (Color veya PackedByteArray gibi diğer türler `JSON.stringify`'a bırakılır ve string ya da null olabilir; (belirsiz: kesin çıktı)).
Örnek: `{"at": Vector3(1,2,3)}` şuna dönüşür: `{"at":{"$v":[1.0,2.0,3.0]}}`.

#### `in(value)` (özel)
Tersi. Tam sayı değerli ve büyüklüğü 2^53'ün altında olan bir FLOAT int olur (böylece öldürme sayısı `3.0` değil `3` kalır). Array'ler özyinelemeli yeniden kurulur. Tam olarak tek anahtarı `$v` olan ve 3 sayılık bir array tutan Dictionary, Vector3 olur. Diğer dictionary'ler değerleri dönüştürülerek yeniden kurulur. Başka boyutta bir `$v` array'i normal dictionary olarak kalır. Geri kalan her şey değişmeden döner. Sınır durumu: sunucudan gelen tam sayı değerli her float, gerçek bir `2.0` bile, int `2` olur.

#### `ansekai_godot::to_json(value)`
`JSON.stringify(out(value))`. Bir String döndürür.

#### `ansekai_godot::from_json(text)`
Null işaretçi veya boş string için null Variant döndürür. Aksi halde `in(JSON.parse_string(utf8 text))`. Geçersiz JSON, Godot'tan null verir (hata bildirilmez).

### `Ansekai/SDKs/godot/src/request.hpp` ve `request.cpp` — sunucuya tek bir çağrı

`AnsekaiRequest`, `RefCounted` sınıfından türer. Her asenkron çağrının döndürdüğü nesnedir. `await request.done` yapılır; sinyal, `ok`, `error`, `status`, `retry_after`, `body` ve `protocol` anahtarlarını taşıyan bir Dictionary sonucu getirir (SDK sonucu `protocol` alanını, modülün istediği bağlantıyla doldurur, örneğin `websocket`; kullanılan bağlantı doğruysa boştur).

#### `get_id()` / `set_id(id)`
SDK çağrı kimliği (call id; çağrı başlayana kadar 0). `id` özelliği (yalnızca okunur) bağlıdır. `AnsekaiClient::begin` onu ayarlar; `AnsekaiClient::cancel` ve `transfer_progress` onu okur.

#### `is_finished()`
`finish` çalıştıktan sonra true.

#### `get_result()`
Saklanan sonuç Dictionary'si (finish'ten önce boş). Oyun sinyali kaçırdıysa işe yarar.

#### `finish(result)`
Bitti olarak işaretler, sonucu saklar, `done(result)` yayar. Ana iş parçacığında, client'ın poll'u içinde çalışır (erken başarısızlıklarda ertelenmiş olarak). Ayrıca betiklere de bağlıdır (böylece `call_deferred("finish", ...)` çalışır). Oyun bunu elle çağırmamalıdır. İki kez çağırmak sinyali iki kez yayar.

#### `fail_later(error)`
Başlayamayan bir çağrı içindir. `call_deferred("finish", failure(error))` kullanır; böylece bir sonraki boşta (idle) karede cevap verir; çağrıdan hemen sonra kurulan bir `await` yine de bunu duyar.

#### `result_of(result, bytes)` (statik)
Bir SDK `ansekai_result` değerini Dictionary'ye çevirir: `ok` (error null ise), `error` (string veya boş), `status` (HTTP durumu, cevap gelmediyse 0), `retry_after` (beklenecek saniye, `rate_limited` hatasıyla birlikte ayarlanır), `protocol` (string veya boş, yukarıya bakın). Gövde (body): `bytes` true ise ve hata yoksa `body`/`body_size` içeriğinin PackedByteArray kopyası; aksi halde `from_json(body)`. Yalnızca `AnsekaiClient::on_done` bunu çağırır. SDK gövde yokken `"null"` yazar; `from_json` bunu null yapar.

#### `failure(error)` (statik)
Standart başarısız sonucu kurar: ok false, verilen error, status 0, retry_after 0, protocol boş, body null.

#### `_bind_methods()`
`get_id`, `is_finished`, `get_result`, `finish` metotlarını; `id` özelliğini; `done(result: Dictionary)` sinyalini bağlar.

### `Ansekai/SDKs/godot/src/client.hpp` ve `client.cpp` — her şeyin sahibi olan node

`AnsekaiClient`, `Node` sınıfından türer. Oyun başına bir tane. Native client'ı, ayarları, bekleyen çağrıları, katılınan odaları ve abonelikleri, ayrıca yüklenen içeriği (metinler ve uzak yapılandırma, remote config) tutar.

Kullanım:
```gdscript
ansekai.url = "https://ansekai.dev"
ansekai.game_key = "key from the SDK page of the panel"
var result = await ansekai.guest().done
```

#### Anonim namespace içindeki yardımcılar
- `text(String) -> std::string`: UTF-8 kopya.
- `disk(path) -> std::string`: yol `res://` veya `user://` ile başlıyorsa `ProjectSettings` ile gerçek dosya yoluna çevirir, aksi halde olduğu gibi döndürür. Depolama, yükleme ve indirmede kullanılır.
- `account(email, password) -> Dictionary`: `{"email","password"}`.

#### `~AnsekaiClient()` ve `_exit_tree()`
İkisi de `close()` çağırır.

#### `_ready()`
Node'u `ansekai_clients` grubuna ekler (AnsekaiSync, yani `demo/addons/ansekai/sync` içindeki sync node'ları, client'ı bu gruptan bulur) ve işlemeyi (processing) açar.

#### `_process(delta)`
Native client varsa `ansekai_poll` çağırır. SDK callback'lerinin çalıştığı tek yer burasıdır, bu yüzden tüm sinyaller ve await'ler ana iş parçacığında gelir. Maliyet: karede bir çağrı; ilk çağrı client'ı üretene kadar hiçbir şey olmaz.
İçindeki bir sinyalin işleyicisi düğümü serbest bırakabilir, sahneyi değiştiren biri gibi; bu yüzden poll'dan sonra düğümün hiçbir şeyine dokunulmaz.

#### `close()` (özel)
Her odayı ve aboneliği ayırır (artık hiçbir şeye cevap vermezler), native client'ı yok eder, bekleyen her kaydı siler (hâlâ bekleyen çağrılar sinyalleri olmadan atılır), kapları (container) temizler. İki kez çağırmak güvenlidir. Sıra önemlidir: odalar ve abonelikler native client ölmeden önce ayrılır.
Bir poll'un içinde, oyunun bir işleyicisinde çalışabilir: SDK o zaman bekleyen cevapları atar ve o poll bitince biter.

#### `native()`
SDK client'ını döndürür, ilk çağrıda ayarlardan üretir. Önceki bir deneme başarısız olduysa (`failed_`) hemen null döndürür. `ansekai_options_init` ile `ansekai_options` kurar: url, game key, depolama yolu (özellik boşsa null, yani oturum kaydedilmez), zaman aşımı, CA PEM (boşsa null), güvensiz TLS bayrağı, `sdk = "godot"` (bir oyunun sahibi SDK sayfasında Godot'u kapatabilir; sunucu eklentiyi bu değerle tanır), threads. Üretildikten sonra `ansekai_on_session` ile `on_session` kaydeder. Başarılı olması için geçerli bir URL ve anahtar gerekir (native SDK karar verir; (belirsiz: kesin doğrulama, SDK içindedir)). Client oluştuktan sonra yapılan ayar değişiklikleri etkisizdir; yalnızca url ve game_key başarısızlık bayrağını sıfırlar.

#### `Launch` (`client.hpp` içindeki tür takma adı)
`std::function<uint64_t(ansekai_client*, ansekai_callback, void*)>`: tek bir SDK çağrısını başlatıp kimliğini döndüren küçük bir işlev (0 = başlamadı). `begin` bir tane alır.

#### `begin(bytes, launch, content)`
Her asenkron çağrının ortak başlangıcı. Bir `AnsekaiRequest` oluşturur. Client yoksa, url veya game key boşsa `fail_later("invalid_key")`, aksi halde `"network_error"`. Aksi halde bir `Pending {owner, request, bytes, content}` ayırır ve `launch(client, on_done, pending)` çağırır. SDK bir kimlik döndürür; 0, çağrının başlamadığı anlamına gelir (SDK bu durumda asla geri çağırmaz): pending silinir ve `fail_later("invalid_request")`. Aksi halde pending `pending_` içinde saklanır ve kimlik request üzerine yazılır. `bytes`, cevap gövdesinin ham bayt olduğu anlamına gelir (indirmeler); `content`, cevabın client'ın metinleri ve yapılandırması olacağı anlamına gelir. `request`, `find_match`, `load_content`, yüklemeler/indirmeler ve `AnsekaiRoom::send`, `sync_spawn`, `sync_despawn` tarafından çağrılır. Dikkat: dönen request sonucun tek sahibidir; Pending bir Ref tutar, bu yüzden request çağrı bitene kadar yaşar.

#### `on_done(user, result)` (statik)
SDK callback'i. Pending'i kümeden çıkarır, sonuç Dictionary'sini kurar ve içerik çağrısı için: ok ise ve gövde bir Dictionary ise `content_` olarak saklar; hata `no_content` ise `content_` temizlenir. Pending'i siler (önce request için bir Ref alarak) ve `finish` çağırır. İçerik sinyalden önce saklanır, böylece bir await onu görür.

#### `on_session(user, change)` (statik)
`session_changed(reason, player, error)` sinyalini yayar. `reason` sabitlerden biridir (aşağıda). `player` JSON'dan ayrıştırılır; `error` null ise boş stringdir.

#### `on_assigned(user, room)` (statik)
Eşleştiricinin (matchmaker) atadığı odanın ayrıştırılmış JSON'u ile `assigned(room_dictionary)` yayar. Yalnızca `listen_assigned(true)` ile kaydedilir.

#### `forget(subscription)`
Bir aboneliği kaldırır: tanıtıcısını `subscriptions_` içinde bulur, client yaşıyorsa `ansekai_unsubscribe` çağırır, aboneliği ayırır, siler. `AnsekaiSubscription::stop` tarafından çağrılır. Bilinmeyen tanıtıcı: sessizce döner.

#### Ayarlar (setter ve getter'lar)
- `set_url` / `get_url`: sunucu URL'si. Ayarlamak `failed_` değerini sıfırlar.
- `set_game_key` / `get_game_key`: panelin SDK sayfasındaki anahtar. Ayarlamak `failed_` değerini sıfırlar.
- `set_storage_path` / `get_storage_path`: oturumun tutulduğu dosya; varsayılan `user://ansekai.json`. Boş, kaydetme demektir ki kaydedilmez.
- `set_timeout_ms` / `get_timeout_ms`: varsayılan 10000.
- `set_ca_pem` / `get_ca_pem`: PEM biçiminde ek güvenilir CA sertifikaları (inspector'da çok satırlı).
- `set_insecure_tls` / `get_insecure_tls`: sertifika kontrolünü atlar, yalnızca yerel testler için. SDK başlığına göre yalnızca bu makine için, localhost, 127.x ve ::1, çalışır; diğer adresler her zaman denetlenir.
- `set_threads` / `get_threads`: aynı anda ağda bekleyebilen çağrı sayısı; 0 veya daha küçük değerler 3 olur; inspector aralığı 1 ile 32 (setter'ın kendisi üst sınır koymaz).
Hepsi "ilk çağrı client'ı ürettiğinde okunur".

#### `version()` (statik)
`ansekai_version()` değerinin String'i, eklentinin içindeki native SDK sürümü, örneğin "1.0.0".

#### Auth metotları
Hepsi genel `request()` ile bir request kurar:
- `register_player(email, password)` -> `auth.register` (GDScript'te `register` adıyla bağlıdır, çünkü orada `register` sorun değildir).
- `login(email, password)` -> `auth.login`.
- `guest()` -> `auth.guest` (anonim hesap).
- `upgrade(email, password)` -> `auth.upgrade` (misafir, e-posta hesabı olur, aynı oyuncu kimliği).
- `google(id_token)` -> `{"idToken"}` ile `auth.google`; token oyuncunun platformunda Google'dan gelir.
- `upgrade_google(id_token)` -> `{"idToken"}` ile `auth.upgrade`.
- `logout()` -> `auth.logout`.
- `me()` -> `auth.me`. SDK aldığı oyuncuyu saklar, `player()` artık onu verir ve `session_changed` sessiz kalır.
SDK oturumu depolama yolunda saklar.

#### `forgot_password(email, language)`, `reset_password(ticket, code, password)`
Parolasını unutan oyuncu e-postayla bir kod alır. `forgot_password`, `{"email", "locale"}` ile `auth.forgot` çağırır; gövdesi `{"ticket"}` olur, kimsenin kullanmadığı bir e-posta için de öyle, böylece kimin oynadığını kimse öğrenemez. `reset_password`, `{"ticket", "code", "password"}` ile `auth.reset` çağırır. İkisi de oturum istemez ve oturum açmaz: oyuncunun bütün oturumları biter, oyun yeni parolayla `login` çağırır.

#### `verify_email(language)`, `change_email(email, password, language)`, `confirm_email(ticket, code, current_code)`
Oturum açmış oyuncu için. `verify_email`, `{"locale"}` ile `auth.verify` çağırır; gövdesi `{"ticket"}`. `change_email`, `{"email", "password", "locale"}` ile `auth.email` çağırır; gövdesi `{"ticket", "currentCode"}`: `currentCode` true ise hesabın şu anki adresi de kendi kodunu almıştır. `confirm_email`, `{"ticket", "code", "currentCode"}` ile `auth.confirm` çağırır ve ikisinden birini bitirir; istenmediyse `current_code` boştur. Gövdesi `{"player"}` olur, oturum sürer ve `session_changed`, `ANSEKAI_UPGRADED` ile gelir. E-posta değiştiyse oyuncunun diğer bütün oturumları biter.

Oturum yoksa bu üçü `not_signed_in` cevabını verir. Oyuncuya gösterilecek hatalar: `wrong_code`, `code_expired` (beş yanlış kod, süresi dolmuş ya da kullanılmış bir ticket), `invalid_credentials` (`change_email` parolası yanlış), `invalid_password` (yeni parola 8 karakterden kısa, deneme hakkı harcamaz), `mail_off` (panelde mail hesabı yok), `email_taken`, `already_verified`, `no_email` (misafir), `verify_first` (parolası olmayan bir hesap, e-postasını ancak şu ankini doğruladıktan sonra değiştirir).

#### `language_of(language)` (anonim namespace)
Bir çağrının istediği dil: verilen dil, boşsa `tr_TR` gibi `OS.get_locale`. `load_content`, `forgot_password`, `verify_email` ve `change_email` kullanır.

#### `player()`
Oturum açmış oyuncuyu Variant (Dictionary) olarak ya da null döndürür. `ansekai_player` iki kez çağrılır: önce boyutu öğrenmek için null tamponla, sonra doldurmak için (olağan iki çağrılı boyut deseni). Gerekirse client'ı üretir. Oturum açık değilse null. Dictionary sunucunun gönderdiğidir: `id`, `email` (misafirde null), `guest` ve `verified` (oyuncu e-postasını doğruladıysa true). 1.21 öncesi bir sunucu `verified` göndermez, o zamandan kalan bir oturumda da `me()` çağrılana kadar yoktur. GDScript olmayan bir anahtarda durur, bu yüzden `player().get("verified", false)` ile oku.

#### `request(method, params)`
Bir modülün herhangi bir metodu, örneğin `{"key":"level","value":3}` ile `data.set`. params'ı `to_json` ile çevirir, string'leri lambda içine kopyalar ve `begin` üzerinden `ansekai_call` çağırır. Varsayılan params boş dictionary'dir.

#### `protocol(module)`
SDK'nın bir modül için hangi taşıma (transport) kullandığını döndürür: `websocket`, `webtransport`, `tcp`, `udp` veya `http`. Client yoksa ya da SDK null döndürürse `"http"` değerine düşer.

#### `subscribe(path)`
Bir `AnsekaiSubscription` üretir. Client yoksa ayrılmamış (unattached) bir abonelik döndürür (asla tetiklenmez). Kullanıcı işaretçisi olarak aboneliği vererek `ansekai_subscribe` çağırır; tanıtıcı 0 başarısızlık demektir (dönen nesnenin tanıtıcısı 0'dır ve asla tetiklenmez). Başarıda aboneliği bağlar ve `subscriptions_` içinde saklar (harita onu canlı tutar, böylece SDK işaretçisi geçerli kalır).

#### `find_match(template_name, region)`
Bir oda şablonu için eşleştirmeyi başlatır. Boş region null olur (sunucu karar verir). `ansekai_match` kullanır. Sonuç gövdesi oyuna odayı söyler (belirsiz: kesin gövde biçimi, sunucu belirler). `cancel_match` ile iptal edilir. `find_match` adıyla bağlıdır, argüman adı `template`.

#### `load_content(language)`
Panelde yayımlanan metinleri ve uzak yapılandırmayı yükler. Boş dil, cihaz yerel ayarı (locale) demektir (`OS.get_locale`, örneğin `tr_TR`; sunucu bunu `tr-TR` olarak okur). Cevabın saklanması için `content` bayrağıyla `ansekai_content` çağırır.

#### `content_text(key, params, fallback)` (GDScript adı `text`)
Yüklenen içerikten bir anahtarın metnini döndürür; yoksa fallback, fallback boşsa anahtarın kendisi. Sonra her `{name}` ifadesini `params.name` ile değiştirir. Örnek: metin `"Hello {name}"`, params `{"name":"Mia"}` sonucu `"Hello Mia"` verir. Herhangi bir yüklemeden önce anahtarı döndürür.

#### `has_text(key)`
Anahtar yüklenen metinlerde varsa true.

#### `content_config(key, fallback)` (GDScript adı `config`)
Bir uzak yapılandırma değeri döndürür. Yoksa fallback. Fallback bir float ve değer bir int ise float'a çevirir. Fallback null ise ya da değerle aynı türdeyse değeri döndürür; aksi halde fallback (tür koruması).

#### `get_content_language()` / `get_content_version()`
Yüklenen içeriğin dili ve sürümü (yüklemeden önce ya da `no_content` sonrasında boş / 0).

#### `cancel_match()`
Client varsa `ansekai_cancel_match` çağırır. Client üretmez.

#### `join(room_id, binary)`
Bir odaya katılır. Bir `AnsekaiRoom` oluşturur; client yoksa oda ertelenmiş olarak `failed("network_error")` yayar; SDK tanıtıcı 0 döndürürse ertelenmiş `failed("invalid_request")`. Aksi halde odayı bağlar, `rooms_` içinde tutar (SDK, oda ayrıldıktan sonra da onu geri çağırabilir, bu yüzden client katıldığı her odayı tutar), `room_joined(room)` yayar ve odayı döndürür. `binary` (varsayılan true) ikili biçimi seçer; sync işlevleri yalnızca ikili biçimde çalışır. Sinyalleri döndükten sonra bağlama desenine dikkat: olay sinyalleri poll içinde sonra gelir, bu yüzden `join`'den hemen sonra bağlamak sorun değildir.

#### `rooms()`
Katılınmış ve bitmemiş odaların Array'i (en yeni sonda).

#### `listen_assigned(listen)`
Atamalar için callback'i `ansekai_on_assigned` ile kaydeder veya temizler (null callback). Varsayılan true. Gerekirse client'ı üretir.

#### `upload(bytes, options)`
Bellekteki baytları yükler. Baytları lambda için bir std::string içine kopyalar. `options` JSON'a çevrilir (anahtarları SDK belirler; (belirsiz: seçenek anahtarlarının listesi)).

#### `upload_file(path, options)`
Diskten bir dosya yükler (yol `user://`, `res://` veya herhangi bir yol olabilir). Dosyayı SDK okur.

#### `download(file_id, offset, length)`
Belleğe indirir; `begin` `bytes = true` ile çağrılır, böylece `body` bir PackedByteArray olur. Offset ve length varsayılan 0'dır (length 0 muhtemelen "sona kadar" demektir; (belirsiz: SDK tanımlar)).

#### `download_file(file_id, path)`
Doğrudan diskteki bir dosyaya indirir. Gövde JSON'dur.

#### `transfer_progress(request)`
Bir yükleme veya indirme request'i için `{running, done, total}` döndürür. Client yoksa, request geçersizse ya da SDK hiçbir aktarımın çalışmadığını söylüyorsa `running` false olur.

#### `cancel(request)`
Bir çağrıyı durdurur; "aborted" hatasıyla biter. Client yoksa, ref geçersizse ya da kimlik 0 ise hiçbir şey yapmaz.

#### `_bind_methods()`
Yukarıdakilerin hepsini bağlar. Özellikler: `url`, `game_key`, `storage_path`, `timeout_ms`, `ca_pem`, `insecure_tls`, `threads`. Betikler için ad değişiklikleri: `register_player`, `register` olur; `content_text`, `text` olur; `content_config`, `config` olur. Varsayılanlar: `request` params boş, `find_match` region boş, `load_content`, `forgot_password`, `verify_email` ve `change_email` language boş, `confirm_email` current_code boş, `text` params boş ve fallback boş, `config` fallback null, `join` binary true, `listen_assigned` true, `upload`/`upload_file` options boş, `download` offset ve length 0. Sinyaller: `session_changed(reason:int, player, error:String)`, `assigned(room:Dictionary)`, `room_joined(room)`. Sabitler: `ANSEKAI_SIGNED_IN` (1), `ANSEKAI_SIGNED_OUT` (2), `ANSEKAI_SESSION_ENDED` (3, error "not_signed_in" veya "token_expired" der), `ANSEKAI_UPGRADED` (4). Statik metot `version`.

#### Bilinmesi gereken özel üyeler
`Pending` (owner, request, bytes, content), `client_`, `failed_`, `content_` (version, language, texts, config içeren dictionary), `pending_` (küme), `rooms_`, `subscriptions_` (tanıtıcıya göre harita).

### `Ansekai/SDKs/godot/src/room.hpp` ve `room.cpp` — bu oyuncunun katıldığı bir oda

`AnsekaiRoom`, `RefCounted` sınıfından türer. `AnsekaiClient::join` tarafından üretilir. Olaylar poll içinde sinyal olarak gelir. SDK ile sahibi üzerinden konuşur (`owner_->native()`), bu yüzden `detach()` sonrasında her çağrı zararsız olur (false, 0, boş döndürür).

#### Yardımcılar (anonim namespace)
- `pose(data)`: 3 elemanlı `position` ve `velocity` array'lerini Vector3'e, 4 elemanlı `rotation` array'ini Quaternion'a yerinde (in place) çevirir. Gereklidir, çünkü SDK olayları pozu array olarak taşıyabilir. Diğer boyutlara dokunmaz.
- `number(options, name, fallback)`: bir int veya float seçeneğini float olarak okur, yoksa fallback.
- `vector(options, name, out[3])`: bir Vector3 seçeneğini float array'ine kopyalar; seçenek yoksa array'e dokunmaz.

#### `attach(owner, handle)` / `detach()`
Sahibi ve tanıtıcıyı ayarlar; detach yalnızca sahibi temizler.

#### `native()` (özel)
`owner_->native()` ya da null.

#### `on_event(user, event)` (statik)
SDK oda callback'i. `event->data` JSON'unu ayrıştırır ve türe göre dallanır:
- `ANSEKAI_ROOM_JOINED`: joined'ı ayarlar, `joined(info, players)` yayar (players varsayılan boş array).
- `ANSEKAI_ROOM_MESSAGE`: `message(data)` yayar. Odanın kodunun send veya broadcast ile gönderdiği budur.
- `ANSEKAI_ROOM_STATE`: `state_changed(change)` yayar. SDK başlığına göre change içinde set, removed, full, time vardır; tam duruma `state()` ile ulaşılır.
- `ANSEKAI_ROOM_CLOSED`: `end()` çağırır, `closed(reason, result)` yayar.
- `ANSEKAI_ROOM_KICKED`: `end()`, `kicked`. Oyuncu yeniden katılabilir.
- `ANSEKAI_ROOM_LOST`: `end()`, `lost` (bağlantı koptu ama oda bitmedi).
- `ANSEKAI_ROOM_FAILED`: `end()`, `failed(error)`, error varsayılan olarak `network_error`.
- `ANSEKAI_ROOM_SYNC_SPAWNED`: pozlar çevrilir, nesne numarasıyla `others_` içinde saklanır, `sync_spawned` yayılır.
- `ANSEKAI_ROOM_SYNC_DESPAWNED`: `others_` içinden kaldırır, `sync_despawned(object)` yayar.
- `ANSEKAI_ROOM_SYNC_CORRECTED`: sunucu bir hareketi geri aldı (duvardan geçme, çok hızlı, zıplama); poz çevrilmiş olarak `sync_corrected` yayar. Oyun nesneyi oraya koymalıdır.
- `ANSEKAI_ROOM_SYNC_AUTHORITY`: bir nesneyi kimin tuttuğu değişti; pozlar çevrilir, sonra `sync_authority` yayılır.
- default: yok sayılır.
Sinyal çıkarken odaya bir `Ref` tutar: yoksa client'ı serbest bırakan bir işleyici sonuncusunu bırakırdı.

#### `get_handle()`
SDK tanıtıcısı int olarak.

#### `send(message)`
Odanın kodunun `ansekai.on("message")` içinde duyduğu bir mesaj gönderir. Bir request döndürür; oda mesajı aldığında done tetiklenir. Ayrılmışsa (detached): request `room_not_found` ile başarısız olur. Mesaj `to_json` üzerinden gider.

#### `input(message)`
Aynısı ama bekleme ve request yok, her karedeki girdiler için. Gönderildiyse true döndürür; oda yoksa ya da SDK reddederse false. `ansekai_room_input` çağırır.

#### `leave()`
Önce `end()` çağırır (böylece hemen bitmiş olarak işaretlenir), sonra `ansekai_room_leave`. Kendi ayrılışın için sinyal yayılmaz.
Ondan sonra odanın hiçbir sinyali de gelmez, beklemekte olan da.

#### `end()` (özel)
joined false, ended true, `others_` temizlenir.

#### `is_joined()` / `is_ended()`
`joined` olayından oda bitene ya da bu oyuncu ayrılana kadar true; ve bittikten sonra (ended için) true.

#### `sync_spawn(options)`
Odada bu oyuncunun bir nesnesini oluşturur ve diğerlerine bildirir. İkili biçim gerekir. Seçenekler (hepsi isteğe bağlı): `shape` ("capsule" varsayılan, "sphere", "box"), `radius`, `height`, `max_speed`, `step`, `skin` (float'lar, SDK varsayılanları `ansekai_sync_options_init` içindedir; `shape` ile `skin` arası, `size` ve `center` yalnızca Ansekai 1.18'e kadar olan sunucularda geçerlidir, daha yenileri odanın şablonuyla denetler), `size` (box için Vector3), `center`, `position` (Vector3), `rotation` (Quaternion olmalıdır, diğer türler yok sayılır; `size`, `center` ve `position` Vector3 olmalıdır), `prefab` (bir string, örneğin bir sahne yolu, diğer oyuncular onu çizmek için kullanır), `data` (herhangi bir değer, JSON olarak gönderilir). String'ler lambda içine kopyalanır, böylece canlı kalırlar; lambda `made.prefab` ve `made.data` değerlerini `ansekai_sync_spawn`'dan hemen önce ayarlar (SDK, dönerken onları kopyalar). Done sonucunun gövdesinde nesne numarası vardır (başlık örneğinde `made.body.object`). Ayrılmışsa: `room_not_found`.

#### `sync_despawn(object)`
Kendi nesnelerinden birini kaldırır; diğerleri `sync_despawned` alır. Ayrılmışsa: `room_not_found`.

#### `sync_move(object, position, rotation, velocity)`
Kendi nesnelerinden birinin şu an nerede olduğunu gönderir. Hareketsiz dururken bile her karede çağrılmalıdır. Kendisine ait olmayan bir nesne ya da kaybolmuş bir oda için false döndürür. Velocity varsayılan olarak sıfır Vector3'tür. Bir world varsa sunucu hareketi denetler.

#### `sync_sample(object, time)`
Başka bir oyuncunun nesnesinin bir oda zamanında nerede olduğu. `{position, rotation, velocity}` döndürür ya da ilk anlık görüntüsünden (snapshot) önce boş Dictionary. `render_time` ile birlikte kullanılır.

#### `sync_objects()`
`others_` içeriğinin kopyası: hâlâ orada olan diğer oyuncuların nesneleri, nesne numarasına göre, her biri `sync_spawned`'ın verdiği haliyle.

#### `state()`
Oda kodunun `ansekai.room.state` ile yazdığı tam durum, Dictionary olarak. Ayrılmışsa ya da boşsa boş. `ansekai_room_state` için iki çağrılı boyut desenini kullanır.

#### `time()`, `render_time(delay)`, `ping()`
Oda saati, 1970'ten beri saniye olarak (oda yoksa 0); diğerlerinin çizilmesi gereken an, bir gecikme (delay) verilerek (bağlama varsayılanı 0'dır ve SDK 0 veya daha küçük gecikmeyi 0.1 saniyeye çevirir; oda yoksa 0); gidiş-dönüş süresi saniye olarak (oda yoksa -1, oda henüz ölçmediyse de negatif).

#### `protocol()`
Odanın taşıması: websocket, webtransport, tcp veya udp; oda yoksa boş.

#### `_bind_methods()`
Yukarıdakilerin hepsini bağlar (`get_handle` ve yalnızca okunur özellik `handle`). Sinyaller: `joined(info, players)`, `message(data)`, `state_changed(change)`, `closed(reason, result)`, `kicked`, `lost`, `failed(error)`, `sync_spawned(object)`, `sync_despawned(object:int)`, `sync_corrected(correction)`, `sync_authority(authority)`.

### `Ansekai/SDKs/godot/src/subscription.hpp` ve `subscription.cpp` — bir Realtime Database dinleyicisi

`AnsekaiSubscription`, `RefCounted` sınıfından türer. Bir yolda şu an ne olduğunu ve o yolda ve altındaki her değişikliği gösterir.

#### `attach(owner, handle)` / `detach()`
Sahibi ayarlar veya temizler. `detach` tanıtıcıyı korur.

#### `on_change(user, change)` (statik)
`changed(path, value, deleted, revision)` yayar. Value ayrıştırılmış JSON'dur. Düğüm silindiyse `deleted` true olur.
Sinyal çıkarken aboneliğe bir `Ref` tutar, bir işleyici onu durdurabilir.

#### `get_handle()`
SDK tanıtıcısı int olarak (abonelik başarısız olduysa 0).

#### `stop()`
Sahipten onu `forget` etmesini ister. Yolda olan bir değişiklik teslim edilmez. Ayrılmışsa hiçbir şey yapmaz.

#### `_bind_methods()`
`get_handle`, `stop` metotlarını; `handle` özelliğini; `changed` sinyalini bağlar.

### `Ansekai/SDKs/godot/src/timeline.hpp` ve `timeline.cpp` — diğer oyuncuların yumuşatılması

`AnsekaiTimeline`, `RefCounted` sınıfından türer ve `ansekai_timeline` değerini sarmalar. Anlık görüntüler gönderilir (bir zaman ve N sayı) ve daha sonraki bir zaman için değerler istenir; çevresindeki anlık görüntüleri harmanlar.

```gdscript
var line := AnsekaiTimeline.create(4)           # x, y, z, yaw
line.push(change.time, [at.x, at.y, at.z, yaw])
var now := line.sample(room.render_time(), 1 << 3)  # the fourth number is an angle
```

#### `~AnsekaiTimeline()`
`ansekai_timeline_destroy` çağırır (belirsiz: SDK'nın null kabul edip etmediği; timeline hiç üretilmediyse olur). SDK başlığına göre bir timeline tek bir iş parçacığına aittir ve client gerektirmez.

#### `create(count, kept)` (statik)
Anlık görüntü başına `count` sayılı bir timeline üretir (count 1'in altındaysa 1 olur). `kept`, en yeni anlık görüntünün gerisinde kaç saniyelik anlık görüntünün kalacağıdır (bağlamada varsayılan 1.0; 0 veya daha küçükse SDK 1 kullanır).

#### `push(time, values)`
Bir anlık görüntü ekler. Timeline yoksa ya da array'de `count` sayıdan az sayı varsa yok sayılır (sonunun ötesini okurdu).

#### `sample(time, angles)`
O zamandaki count sayıyı, komşu anlık görüntüler arasında harmanlanmış olarak döndürür; henüz hiç yoksa boş array. `angles` bir bit maskesidir (bitmask): i. bit ayarlıysa i. sayı radyan cinsinden bir açıdır ve kısa yoldan döner. Varsayılan 0.

#### `clear()`
Tüm anlık görüntüleri atar.

#### `_bind_methods()`
Statik `create`, `push`, `sample`, `clear` metotlarını bağlar. Sinyal yok.

## Ayarlar, sabitler ve sınırlar

| Ad | Değer | Anlam |
|---|---|---|
| godot-cpp | `godot-4.5-stable` commit'i | API seviyesi; 4.5 ve sonrasında çalışır |
| `ANSEKAI_NATIVE_REF` | bir commit | İndirilirse Ansekai-Native commit'i |
| `ANSEKAI_NATIVE_DIR` | boş, ya da varsa `../native` | Yerel native SDK checkout'u |
| `ANSEKAI_SHARED`, `ANSEKAI_EXAMPLES` | OFF | SDK statik derlenir, örnek yok |
| CXX_STANDARD | 17 | Eklentinin dil seviyesi |
| Output dir | `demo/addons/ansekai/bin` | Kütüphanenin düştüğü yer |
| macOS deployment target | 11.0 | Minimum macOS |
| macOS architectures | `arm64;x86_64` | Evrensel derleme |
| `url` | boş | Sunucu URL'si |
| `game_key` | boş | Panelin SDK sayfasındaki anahtar |
| `storage_path` | `user://ansekai.json` | Oturum dosyası; boş = kaydedilmez |
| `timeout_ms` | 10000 | Çağrı zaman aşımı |
| `threads` | 3 (inspector'da aralık 1-32) | Ağda paralel çağrılar |
| `insecure_tls` | false | TLS kontrollerini atlar |
| `sdk` option | `"godot"` | Sunucunun gördüğü ad |
| Group | `ansekai_clients` | AnsekaiSync client'ı bulmak için kullanır |
| Session reasons | 1 signed in, 2 signed out, 3 ended, 4 upgraded (doğrulanan ya da değişen e-posta da) | `session_changed` nedeni |
| Burada üretilen hata string'leri | `invalid_key`, `network_error`, `invalid_request`, `room_not_found` | Yerel başarısızlıklar |
| Timeline `kept` | varsayılan 1.0 sn | En yeninin gerisinde tutulan geçmiş |
| Float'tan int'e kural | tam sayı değerli ve 2^53'ün altında | `wire::in` |

## Dikkat edilmesi gerekenler

- Ayarlar bir kez okunur. İlk çağrıdan sonra `url` veya `game_key` değiştirilirse, zaten üretilmiş native client eski değerleri korur (yalnızca başarısızlık bayrağı sıfırlanır). Onları ilk çağrıdan önce ayarlayın.
- `native()` ilk çağrıyla tembel (lazy) olarak üretilir; buna `player()`, `protocol()`, `subscribe()`, `join()`, `listen_assigned()` da dahildir. `cancel_match()`, `cancel()` ve `transfer_progress()` onu üretmez.
- Callback'ler yalnızca `_process` içinde çalışır. Node ağaçta değilse ya da işleme kapalıysa hiçbir şey teslim edilmez. Ağaçtan çıkmak `close()` çağırır; bu, bekleyen çağrıları hiçbir sinyal vermeden atar ve client'ı yok eder. Bir client node'u, yeni bir ilk çağrı olmadan `_exit_tree` sonrasında yeniden kullanılamaz (node o zaman yeni bir native client üretebilir, ama odalar ve abonelikler kaybolur).
- `forget`, `close` ve oda depolaması: odalar `close`'a kadar `rooms_` içinden asla çıkarılmaz, bu yüzden çok oda katılan bir uygulamada vektör büyür (bitmiş odalar yalnızca `rooms()` tarafından gizlenir).
- `Pending` nesneleri ham `new`/`delete` ile yönetilir; `on_done` içinde, başarısızlıkta `begin` içinde ve `close` içinde serbest bırakılır. Bu üçlüyü bozmayın.
- Sunucudan gelen tam sayı değerli float'lar int olur. Gerçek bir `2.0`, `2` olur. Sunucuya gönderilen Vector2, z değeri 0 olan bir Vector3 olarak geri döner.
- `sync_*` ikili oda biçimini gerektirir (`join(room, true)`, ki varsayılan budur). `sync_move` her karede çalışmalıdır.
- Bir `done` sinyali, oyun ona geç bağlanırsa bağlanmadan önce tetiklenebilir; `fail_later` await'leri korumak için ertelenmiştir ve yedek olarak `get_result()`/`is_finished()` vardır.
- Eklentinin kendisinden gelen hata sonuçlarında status 0'dır.
- Eklenti yalnızca `ansekai_library_init` dışa aktarmalıdır; daha fazlasını dışa aktarmak Godot'un Mbed TLS'inin ve SDK'nınkinin çakışmasına yol açabilir.
- Alışılmadık türlerin (Color, PackedByteArray, Object) `to_json` çevirisi `out` tarafından ele alınmaz (belirsiz: sonuç).
- `upload`/`download` seçenek anahtarlarını burası değil SDK tanımlar.
- Cevapsız bir çağrının `error`'ı: `network_error` hiçbir sunucu çalıştırmadı, `connection_lost` ve `timeout` çalıştırmış olabilir. Eklenti ve SDK bir yazmayı kendiliğinden asla tekrarlamaz.
- Her sinyal client'ı bitirebilir. SDK'nın yeni bir callback'i, üzerinde sinyal yaydığı şeyi bir `Ref` ile tutmalı ve sonrasında client'ın hiçbir şeyine dokunmamalıdır.

## Nasıl değiştirilir

1. **Client'a yeni bir sunucu çağrısı eklemek.** `client.hpp` içinde `godot::Ref<AnsekaiRequest> my_call(...)` bildirin. `client.cpp` içinde, düz bir metotsa `request("module.method", params)` ile, değilse native SDK'nın yeni bir `ansekai_*` işlevini çağıran `begin(false, lambda)` ile gerçekleştirin (string'leri lambda içine değer olarak kopyalayın). `_bind_methods` içinde `ClassDB::bind_method(D_METHOD(...), ...)` ile bağlayın, isteğe bağlı argümanlar için `DEFVAL` ekleyin.
2. **Yeni bir ayar eklemek.** `client.hpp`/`client.cpp` içine bir üye ve getter/setter ekleyin, `native()` içinde `ansekai_options` içine kopyalayın, metotları bağlayın ve `_bind_methods` içinde `ADD_PROPERTY` ekleyin. Yalnızca ilk çağrıda okunduğunu unutmayın.
3. **Yeni bir oda olayı eklemek.** Enum değerini native SDK'ya ekleyin, `AnsekaiRoom::on_event` içinde bir `case` ile işleyin, `from_json` ile ayrıştırın (pozlar için `pose()` kullanın), sonra `AnsekaiRoom::_bind_methods` içinde `ADD_SIGNAL` ekleyin.
4. **Yeni bir sınıf eklemek.** `GDCLASS` ile `name.hpp/.cpp` oluşturun, `.cpp` dosyasını `CMakeLists.txt` içindeki `add_library`'ye ekleyin, `register_types.cpp` içindeki `initialize` işlevine include edip `GDREGISTER_CLASS` ekleyin (client kullanıyorsa `AnsekaiClient`'tan önce).
5. **JSON'da yeni bir Godot türünü desteklemek.** `wire.cpp` içinde `out` içine bir `case` ve `in` içine tersini ekleyin, `$v` gibi bir sarmalayıcı anahtar kullanarak. Sunucu kodu ve diğer SDK'lar aynı sarmalayıcıyı bilmelidir (belirsiz: `$v` sunucu tarafının nerede olduğu).
6. **macOS için derlemek.** Xcode kurulu bir Mac'te `build-macos.sh` çalıştırın; Xcode başka yerdeyse `XCODE_DEVELOPER` ayarlayın.
