# src mimarisi (Godot eklentisi)

İşlev işlev ayrıntılı notlar: [../guide/tr/godot-src/part-1.md](../guide/tr/godot-src/part-1.md). Dizin: [../guide/tr/godot-src/README.md](../guide/tr/godot-src/README.md). İngilizce: [ARCHITECTURE.md](ARCHITECTURE.md).

## Nedir

Godot 4.5 ve sonrası için bir GDExtension (yerel kütüphane). Beş sınıf ekler: `AnsekaiClient` (bir Node), ve `AnsekaiRequest`, `AnsekaiRoom`, `AnsekaiSubscription`, `AnsekaiTimeline` (RefCounted). Ansekai oyun backend'idir; asıl iş (ağ, TLS, protokoller) Ansekai-Native reposundaki native SDK'dadır ve statik olarak bağlanır. Bu modül ince bir Godot katmanıdır.

## Parçalar ve birbirleriyle konuşmaları

```
            register_types.cpp  (ansekai_library_init, 5 sınıfı kaydeder)

 GDScript --> AnsekaiClient (Node) ----sahip----> native ansekai_client*  (SDK)
                |   |   |
                |   |   +-- pending_  : Pending {owner, request, bytes, content} kümesi
                |   +------ rooms_    : Ref<AnsekaiRoom> vektörü
                |   +------ subscriptions_ : handle -> Ref<AnsekaiSubscription> haritası
                |
                +-- begin() -> AnsekaiRequest (done sinyali)
                +-- join()  -> AnsekaiRoom    (sinyaller)
                +-- subscribe() -> AnsekaiSubscription (changed sinyali)

 AnsekaiTimeline  : tek başına durur, ansekai_timeline'ı sarar (istemci gerekmez)
 wire.cpp         : to_json / from_json; client, request, room, subscription kullanır
```

- `AnsekaiRoom` ve `AnsekaiSubscription` SDK ile sahipleri üzerinden konuşur (`owner_->native()`). `detach()` sonrası hiçbir şey yapmazlar.
- `AnsekaiRequest` yalnız bir sonuç tutucudur; istemci onu yaratır ve bitirir.

## Ana veri akışları

### Bir async çağrı

```
guest() -> request("auth.guest", {}) -> to_json(params)
        -> begin(bytes, launch, content)
             istemci yok? -> fail_later("invalid_key" | "network_error")
             yeni Pending; id = launch(client, on_done, pending)
             id == 0?     -> Pending silinir, fail_later("invalid_request")
             değilse      -> pending_.insert, request.set_id(id)
 ... kareler geçer; _process -> ansekai_poll(client_)
 SDK -> on_done(user, result)
        -> pending_.erase, AnsekaiRequest::result_of (gövde from_json ya da ham bayt)
        -> içerik çağrısı mı? content_ saklanır/temizlenir
        -> Pending silinir, request->finish(result) -> done yayılır
 oyun: await request.done devam eder
```

### Bir oda

```
join(room, binary) -> ansekai_join -> AnsekaiRoom bağlanır, rooms_ içinde tutulur, room_joined yayılır
poll -> AnsekaiRoom::on_event(type) -> sinyal: joined / message / state_changed /
        closed / kicked / lost / failed / sync_spawned / sync_despawned /
        sync_corrected / sync_authority
send()/sync_spawn()/sync_despawn() -> begin(...) -> request;  input()/sync_move() -> doğrudan SDK çağrısı, bool
```

### Veri dönüşümü

```
Variant --wire::out--> (Vector3 -> {"$v":[x,y,z]}) --JSON.stringify--> metin --> SDK
SDK metni --JSON.parse_string--> wire::in (tam sayı gibi float -> int, {"$v":[3 sayı]} -> Vector3) --> Variant
```

## Durum ve nerede durduğu

- Sadece bellek. Bu modülün veritabanı yok, kendisi dosya yazmaz.
- Oturum (giriş) dosyasını native SDK `storage_path` yoluna yazar (varsayılan `user://ansekai.json`, boş ise kaydedilmez). Eklenti sadece `user://` ve `res://` yollarını gerçek yola çevirir (`disk`).
- `AnsekaiClient` içinde: ayarlar (url, game_key, storage_path, timeout_ms, ca_pem, insecure_tls, threads), `client_`, `failed_`, `content_` (version, language, texts, config), `pending_`, `rooms_`, `subscriptions_`.
- `AnsekaiRoom` içinde: handle, owner, joined/ended bayrakları, `others_` (diğer oyuncuların sync nesneleri, nesne numarasına göre).
- Ayarlar bir kez okunur: ilk çağrı native istemciyi yaptığında (`native()`).

## Thread'ler ve kilitler

- Eklentinin kendi thread'i ve kilidi yok.
- SDK ağ için işçi thread'ler kullanabilir (`threads` ayarı, varsayılan 3), ama eklentiye giden tüm geri çağrılar `ansekai_poll` içinde çalışır; onu da `AnsekaiClient::_process` Godot ana thread'inde çağırır.
- Yani her sinyal, await ve kap değişikliği ana thread'de olur. İstemci metotlarını başka thread'lerden çağırmayın (unclear: SDK başlığı bazılarına izin veriyor olabilir; eklenti hiçbir şeyi korumaz).
- `AnsekaiTimeline` SDK başlığına göre tek bir thread'e aittir.

## Nasıl bozulur ve nasıl toparlar

- Başarısız çağrı, `ok` false ve bir `error` metni olan sonuç Dictionary'si verir; yerel hataların status'u 0'dır: `invalid_key`, `network_error`, `invalid_request`, `room_not_found`. Giden ve cevap almayan bir çağrı `connection_lost` ya da `timeout` ile biter, sunucu onu çalıştırmış olabilir.
- Herhangi bir sinyalin işleyicisi client'ı serbest bırakabilir ya da ağaçtan çıkarabilir: bekleyen cevaplar atılır, SDK poll bitince biter.
- `fail_later` bir sonraki boş karede cevap verir; böylece çağrıdan hemen sonra kurulan `await` yine duyar.
- Native istemci yapılamazsa `failed_` kurulur ve `native()` hemen null döner; `url` veya `game_key` ayarlamak onu sıfırlar.
- Odalar `lost` (bağlantı koptu), `failed`, `closed`, `kicked` bildirir; her biri `end()` çağırır.
- Oturum değişiklikleri `session_changed` olarak gelir (sebepler: 1 giriş, 2 çıkış, 3 bitti, 4 yükseltildi; `confirm_email` e-postayı doğruladığında ya da değiştirdiğinde de bu gelir).
- `close()` (`_exit_tree` ve yıkıcıda): odaları ve abonelikleri ayırır, native istemciyi yok eder, bekleyen kayıtları sinyalsiz siler. İki kez çağrılabilir. Sonra yeni bir çağrı yeni native istemci yapar ama eski odalar ve abonelikler gitmiştir.
- Burada otomatik yeniden deneme yok (unclear: varsa native SDK'dadır). Hız sınırı `rate_limited` hatası ve `retry_after` verir.

## Güvenlik sınırları

- Güvendikleri: TLS, token ve oturum dosyası için native SDK; SDK'nın verdiği JSON.
- Kontrol ettikleri: `AnsekaiTimeline::push`, `count`'tan kısa dizileri yok sayar (sonun ötesini okumaz); `wire::in` `$v`'yi yalnızca tam 3 sayılı dizi için çevirir; `native()` boş `storage_path` ve `ca_pem`'i null olarak verir.
- `insecure_tls` sertifika kontrolünü atlar; SDK başlığına göre yalnız bu makine için çalışır: localhost, 127.x ve ::1.
- Kütüphane sadece `ansekai_library_init`'i dışarı verir (`exports.map`, `exports.txt`); böylece eklentideki Mbed TLS, Godot'nunkiyle karşılaşmaz.
- Hareket kararını sunucu verir (hile önleme); eklenti sadece iletir ve `sync_corrected`'ı uygular.
- `game_key` istemci anahtarıdır, gizli deploy anahtarı değildir (unclear: tam yetkileri sunucu belirler).

## Performans sınırları

- Karede bir `ansekai_poll`; iş, o karedeki olay sayısıyla orantılıdır.
- `rooms_` `close()`'a kadar hiç temizlenmez: çok oda girmek onu büyütür.
- Her `Pending` bir heap ayırmasıdır; her çağrı metinleri bir lambdaya kopyalar.
- `wire::out` ve `wire::in` değerleri derin kopyalar.
- `sync_move`, sahip olunan her nesne için her karede çağrılmak üzere tasarlanmıştır.

## Nasıl test edilir

- Bu modülde C++ birim testi yok (unclear: repoda bulunamadı).
- `demo/test/e2e.gd`: gerçek bir sunucuya karşı başsız (headless) Godot betiği; eklentiyi uçtan uca çalıştırır. Backend'in uçtan uca testleri kullanır.
- `demo/test/local.gd`: eklentinin betikleri, sunucusuz: senkron sahne listesi, bir world'ün gittiği adres, deploy key'in dosyası ve e-postayla gelen kodların çağrılarının betiğin içindeki küçük bir sunucuya ne gönderdiği.
- `demo/test/party.gd`: demoyu (Cube Party) gerçek sunucuya karşı çalıştırır: `export` arenayı world olarak gönderir, `play` misafir olarak oynar.
- `.github/workflows/build.yml`: Linux x86_64/arm64, Windows, macOS, Android arm64, iOS arm64 derler ve eklentiyi paketler. Action'ları commit'leriyle adlandırılır; yalnızca bir etikette çalışan `release` işi yazabilir ve depodan hiçbir şey çalıştırmaz.

## Nasıl eklenir veya değiştirilir

1. Yeni sunucu çağrısı: `client.hpp`'de bildirin, `client.cpp`'de `request("module.method", params)` ile ya da `begin(false, lambda)` ile yazın, `_bind_methods`'ta isteğe bağlı argümanlar için `DEFVAL` ile bağlayın.
2. Yeni ayar: üye ve getter/setter, `native()` içinde `ansekai_options`'a kopyalama, bağlama, `ADD_PROPERTY`. Sadece ilk çağrıda okunur.
3. Yeni oda olayı: `AnsekaiRoom::on_event` içine `case`, `from_json` kullanın (poz için `pose()`), `ADD_SIGNAL` ekleyin.
4. Yeni sınıf: `GDCLASS` ile yeni `.hpp/.cpp`, `CMakeLists.txt`'te `add_library`'e ekleyin, `initialize` içinde `GDREGISTER_CLASS` (istemci kullanıyorsa `AnsekaiClient`'tan önce).
5. JSON'da yeni Godot tipi: `wire.cpp`'de `out` ve `in` içine `$v` gibi bir sarmalayıcı anahtarla case ekleyin; sunucu ve diğer SDK'lar aynı şeyi bilmelidir.
6. `Pending` üçlüsünü bozmayın: `on_done`'da, hata durumunda `begin`'de ve `close`'da serbest bırakılır.
7. Dışa aktarma listesi: `exports.map` / `exports.txt`'e asla sembol eklemeyin.
8. macOS derlemesi: Xcode'lu bir Mac'te `build-macos.sh`.
