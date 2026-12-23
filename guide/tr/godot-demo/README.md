# godot-demo (modül dizini)

## Modül nedir

`SDKs/godot/demo`, Godot eklentisiyle (repo Ansekai-Godot) gelen küçük bir Godot 4 projesidir. Ansekai oyun backend'idir. Tsunagi onun io_uring ağ motorudur. Eklenti Godot'a şu sınıfları verir: `AnsekaiClient`, `AnsekaiRoom`, `AnsekaiSync`, `AnsekaiTimeline`, `AnsekaiWorldExport`, `AnsekaiWorldUpload`.

Demo, Cube Party adlı küçük bir çok oyunculu oyundur. Her oyuncu kare bir arenada bir küptür. Sunucu 6 mücevher (gem) bırakır. Bir mücevherin üstünde duran ilk küp puan alır. Topu sunucu hareket ettirir, küpler topu itebilir.

İki işi var. Birincisi, eklentinin gerçek bir oyunda nasıl kullanıldığını göstermek. İkincisi, backend'in uçtan uca testlerinin gerçek sunucuya karşı çalıştırdığı iki test betiğini (`test/e2e.gd`, `test/party.gd`) ve sunucu istemeyen bir tanesini (`test/local.gd`) taşımak.

## Sistemde nerede durur

- Onu kim çağırır: bir kişi Godot'ta açar (ana sahne `res://main.tscn`). Backend testi `Ansekai/backend/tests/e2e/native.py` Godot'u headless başlatır ve `res://test/e2e.gd` ile `res://test/party.gd` dosyalarını çalıştırır.
- O kimi çağırır: `addons/ansekai` içindeki eklentiyi (bir kopya, `godot-src` rehber modülünde anlatılır). Eklenti ağ üzerinden Ansekai sunucusuyla konuşur. Terimler: room, bir node'da (oyun sunucusu makinesi) çalışan oyun oturumudur; `cubes.luau` room'un içinde çalışır. Kumi, panelin görsel betik aracıdır; `cubes.kumi.json` grafiğinden Luau betiğini üretir.

```
Godot (main.gd, cube.gd) --AnsekaiClient/AnsekaiRoom--> Ansekai sunucusu
                                                         |
                                      room, node üzerinde cubes.luau çalıştırır
testler (e2e.gd, party.gd) --aynı eklenti--> gerçek sunucu (native.py başlatır)
```

## Dosya tablosu

| Dosya | İçeriği | Nerede |
|---|---|---|
| `cube.gd` | bir oyuncunun küpü, kendi küpü ya da kopya | [bölüm 1](part-1.md#cubegd--bir-oyuncunun-küpü-kendi-küpü-ya-da-başkasının-kopyası) |
| `cubes.luau` | room betiği (Kumi üretir) | [bölüm 1](part-1.md#cubesluau--cubes-şablonunun-room-betiği) |
| `cubes.kumi.json` | `cubes.luau`'nun kaynağı olan Kumi grafiği | [bölüm 1](part-1.md#demo-klasöründeki-diğer-dosyalar-bağlam-için-okundu) |
| `main.gd` | oyunun tamamı: arena, arayüz, katılma, girdi, kamera | [bölüm 1](part-1.md#maingd--oyunun-tamamı-maintscn-içindeki-main-nodeu) |
| `test/e2e.gd` | eklenti, gerçek sunucuya karşı | [bölüm 1](part-1.md#teste2egd--eklenti-gerçek-bir-sunucuya-karşı) |
| `test/party.gd` | Cube Party'yi gerçek sunucuya karşı oynar | [bölüm 1](part-1.md#testpartygd--cube-partyyi-gerçek-bir-sunucuya-karşı-oynar) |
| `test/local.gd` | eklentinin sunucusuz karar verdikleri | [bölüm 2](part-2.md#testlocalgd--eklentinin-kendi-başına-karar-verdikleri) |
| `main.tscn`, `cube.tscn`, `test/hero.tscn`, `project.godot` | sahneler ve proje ayarları | [bölüm 1](part-1.md#demo-klasöründeki-diğer-dosyalar-bağlam-için-okundu) |
| `addons/ansekai/*.gd`, `sync/`, `world/` | eklentinin betikleri: editör menüsü, senkron gövdeler, world'ler, deploy key | [bölüm 2](part-2.md) |
| `addons/ansekai/bin/` | `src`'den derlenen kütüphane | rehber modülü `godot-src` |
| `*.uid` | Godot kimlikleri, elle düzenlenmez | - |

Sabitler ve sınırlar: [bölüm 1](part-1.md#ayarlar-sabitler-ve-sınırlar). Tuzaklar: [bölüm 1](part-1.md#isıran-şeyler-dikkat-edilecekler). Tarifler: [bölüm 1](part-1.md#nasıl-değiştirilir). Tüm tasarım: [ARCHITECTURE.tr.md](../../../demo/ARCHITECTURE.tr.md).

## Temel kavramlar

- Room: sunucuda çalışan oyun oturumu. İstemci `ansekai.join(room_id)` ile katılır.
- Room state: room'un yazdığı anahtar-değer verisi (`gems/<i>`, `players/<id>`); istemci bunu `state_changed` sinyalinde alır.
- Template (şablon): panelde room'un betik türü, burada `"cubes"`.
- `AnsekaiSync`: bir gövdeye konan, konumunu room'a gönderen ve oyunun listelediği bir sahne olan `prefab` ile diğer oyuncular için kopya üreten node. Ne kadar hızlı gidebileceği odanın şablonunda ayarlanır; `max_speed` yalnızca Ansekai 1.18'e kadar olan sunucularda geçerlidir.
- World (dünya): `AnsekaiWorldExport` ile dışa aktarılıp yüklenen sabit gövdeler (zemin, duvar); room hareketleri bununla denetler. Duvar denetimi iki yerde vardır: sahnede ve room'da.
- Kumi: `cubes.luau`'yu üretir; elle düzenlenmez.
- Guest (misafir): `ansekai.guest()` ile açılan hızlı hesap.

## Yeni gelen için okuma sırası

1. [Bu bölüm nedir](part-1.md#bu-bölüm-nedir) ve [baştan sona nasıl çalışır](part-1.md#baştan-sona-nasıl-çalışır).
2. `cubes.luau`: sunucu tarafı kurallar.
3. `main.gd`: önce `play`, sonra `on_state`, `on_message`, `walk`.
4. `cube.gd`.
5. `test/party.gd`, sonra `test/e2e.gd`.
6. [Isıran şeyler](part-1.md#isıran-şeyler-dikkat-edilecekler) ve [nasıl değiştirilir](part-1.md#nasıl-değiştirilir).
