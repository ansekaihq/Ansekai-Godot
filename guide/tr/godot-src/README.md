# godot-src: modül dizini

## Bu modül nedir

Ansekai bir oyun backend'idir: oyunlar için hesaplar, veri, odalar, dosyalar ve içerik. Tsunagi, onun io_uring ağ motorudur (sunucu tarafı, burada kullanılmaz). Bu modül, Ansekai-Godot reposunun `src/` klasörüdür: Ansekai'nin Godot eklentisi.

Eklenti bir GDExtension'dır. Yani Godot'nun açılışta yüklediği ve motora yeni sınıflar ekleyen yerel (native) bir paylaşımlı kütüphane (`.so`, `.dll`, `.dylib`). godot-cpp ile C++ yazılmıştır; godot-cpp, Godot'nun resmi C++ bağlamalarıdır.

Eklenti ağ protokolünü kendisi konuşmaz. Native SDK'yı (Ansekai-Native reposu, `ansekai/ansekai.h` başlığı) sarar; SDK eklentinin içine statik kütüphane olarak girer. Eklenti sadece Godot tarafını yapar:

- Godot değerlerini JSON metnine çevirir ve geri (`wire`),
- SDK geri çağrılarını Godot sinyallerine ve `await` edilebilir isteklere çevirir,
- SDK poll'unu her karede bir kez çalıştırır; yani her şey ana thread'de olur.

## Sistemde nerede durur

```
GDScript oyun kodu
   |  (await client.guest().done, room.message sinyali, ...)
   v
src/  (bu modül: AnsekaiClient, AnsekaiRequest, AnsekaiRoom, AnsekaiSubscription, AnsekaiTimeline)
   |  (C API: ansekai_call, ansekai_join, ansekai_poll, ...)
   v
Ansekai-Native SDK (statik, aynı kütüphanenin içinde)
   |  (HTTP / WebSocket / WebTransport / TCP / UDP, TLS)
   v
Ansekai sunucusu (main ve node sunucuları)
```

- Onu kim çağırır: Godot'nun kendisi (kütüphaneyi yükler, `ansekai_library_init`'i çağırır), sonra oyun betikleri ve `demo/addons/ansekai/sync` içindeki eklenti betikleri (AnsekaiSync düğümleri istemciyi `ansekai_clients` grubundan bulur).
- O kimi çağırır: godot-cpp (Godot API'si) ve native SDK'nın C API'si.

## Dosya ve bölüm tablosu

Ayrıntıların hepsi [part-1.md](part-1.md) içinde.

| Dosya | Ne içerir | Nerede |
|---|---|---|
| `CMakeLists.txt` | Paylaşımlı kütüphaneyi derler, godot-cpp ve native SDK'yı getirir, sembolleri gizler | [part-1](part-1.md#ansekaisdksgodotcmakeliststxt--paylaşımlı-kütüphaneyi-derler) |
| `build-macos.sh` | Evrensel (arm64 + x86_64) Mac kütüphanesini derler | [part-1](part-1.md#ansekaisdksgodotbuild-macossh--evrensel-universal-mac-kütüphanesi-derler) |
| `src/register_types.cpp` | Giriş `ansekai_library_init`, beş sınıfı kaydeder | [part-1](part-1.md#ansekaisdksgodotsrcregister_typescpp--giriş-noktası-ve-sınıf-kaydı) |
| `src/exports.map`, `src/exports.txt` | Bağlayıcı listeleri: sadece `ansekai_library_init` dışarı çıkar (Linux/Android, Apple) | [part-1](part-1.md#bu-bölüm-nedir) |
| `src/wire.hpp`, `src/wire.cpp` | Variant'tan JSON'a ve geri (Vector3 için `$v`, tam sayı gibi float'lar int olur) | [hpp](part-1.md#ansekaisdksgodotsrcwirehpp--json-dönüşümünü-bildirir), [cpp](part-1.md#ansekaisdksgodotsrcwirecpp--godot-değerlerinden-sdk-jsonuna-ve-geri) |
| `src/request.hpp`, `src/request.cpp` | `AnsekaiRequest`: tek bir async çağrı, `done` sinyali | [part-1](part-1.md#ansekaisdksgodotsrcrequesthpp-ve-requestcpp--sunucuya-tek-bir-çağrı) |
| `src/client.hpp`, `src/client.cpp` | `AnsekaiClient` node'u: ayarlar, giriş, çağrılar, içerik, yüklemeler, eşleştirme | [part-1](part-1.md#ansekaisdksgodotsrcclienthpp-ve-clientcpp--her-şeyin-sahibi-olan-node) |
| `src/room.hpp`, `src/room.cpp` | `AnsekaiRoom`: olaylar sinyal olarak, mesajlar, AnsekaiSync çağrıları | [part-1](part-1.md#ansekaisdksgodotsrcroomhpp-ve-roomcpp--bu-oyuncunun-katıldığı-bir-oda) |
| `src/subscription.hpp`, `src/subscription.cpp` | `AnsekaiSubscription`: Realtime Database dinleyicisi | [part-1](part-1.md#ansekaisdksgodotsrcsubscriptionhpp-ve-subscriptioncpp--bir-realtime-database-dinleyicisi) |
| `src/timeline.hpp`, `src/timeline.cpp` | `AnsekaiTimeline`: anlık görüntüleri yumuşatma | [part-1](part-1.md#ansekaisdksgodotsrctimelinehpp-ve-timelinecpp--diğer-oyuncuların-yumuşatılması) |
| ayarlar ve sabitler | varsayılanlar, sınırlar, hata metinleri | [part-1](part-1.md#ayarlar-sabitler-ve-sınırlar) |
| tuzaklar | dikkat edilmesi gerekenler | [part-1](part-1.md#dikkat-edilmesi-gerekenler) |
| tarifler | nasıl değiştirilir | [part-1](part-1.md#nasıl-değiştirilir) |

Modülün mimarisi (akışlar, thread'ler, hata, testler): [../../../src/ARCHITECTURE.tr.md](../../../src/ARCHITECTURE.tr.md).

## Temel kavramlar

- **Oda (room)**: sunucuda kendi kodu, durumu ve oyuncuları olan canlı bir maç. `AnsekaiRoom`, oyuncunun bu odaya bakan tarafıdır.
- **Plugin (sunucu tarafı)**: odada çalışan Luau kodu; burada "odanın kodu" diye geçer.
- **Sync (AnsekaiSync)**: hareketli nesnelerin oyuncular arasında isteğe bağlı eşitlenmesi; sunucu kontrolü (hile önleme) vardır. İkili (binary) oda biçimi ister.
- **World**: sunucunun hareketleri denetlemek için kullandığı sabit sahne (duvarlar, zemin).
- **Realtime Database (RTDB)**: değerlerden oluşan bir ağaç; abonelik bir yoldaki değişiklikleri dinler.
- **Handle**: native SDK'nın bir oda veya abonelik için verdiği sayı.
- **Poll**: SDK olayları kuyruğa koyar; `ansekai_poll` geri çağrıları onu çağıran thread'de çalıştırır. Node bunu `_process` içinde çağırır.
- **Pending**: istemcinin çalışan her çağrı için tuttuğu küçük kayıt (sahip, istek, bayraklar). Ham `new`/`delete`.
- **İçerik (content)**: panelde yayımlanan metinler ve uzaktan ayar; `load_content` yükler.
- **`$v` sarmalayıcısı**: Vector3'ün JSON olarak yolculuğu: `{"$v":[x,y,z]}`.

## Yeni gelen için okuma sırası

1. [part-1.md](part-1.md#baştan-sona-nasıl-çalışır) içinde "Bu bölüm nedir" ve "Baştan sona nasıl çalışır".
2. `register_types.cpp`, sonra `request` (en küçük sınıf).
3. `wire` (veri kuralları), sonra `client` (büyük olan: `native`, `begin`, `on_done`, `close`).
4. `room`, `subscription`, `timeline`.
5. [Dikkat edilmesi gerekenler](part-1.md#dikkat-edilmesi-gerekenler), sonra [ARCHITECTURE.tr.md](../../../src/ARCHITECTURE.tr.md), sonra [Nasıl değiştirilir](part-1.md#nasıl-değiştirilir) tarifleri.
6. En son `CMakeLists.txt` ve `build-macos.sh`.
