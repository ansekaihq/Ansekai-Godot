# Ansekai-Godot deposuna katkı

İngilizce: [CONTRIBUTING.md](CONTRIBUTING.md). Yardımın için teşekkürler.

Bu depo Ansekai'nin Godot eklentisi (GDExtension); native SDK üzerine kuruludur, Cube Party demo projesiyle gelir.

İlk pull request'inde Ansekai'nin CLA'sını imzala, bkz. [CLA.md](https://github.com/ansekaihq/Ansekai/blob/main/CLA.md).

## Kurulum

CMake, Ninja, bir C++ derleyici, Git ve Python 3 (Mac'te Xcode, Windows'ta C++ ile Visual Studio 2022). godot-cpp ve native SDK kendiliğinden gelir: bu depo Ansekai'nin `SDKs/godot` içindeyse `../native`'den, `ANSEKAI_NATIVE_DIR`'den veya GitHub'dan.

## Derleme

```sh
./build-macos.sh                                  # macOS
for target in template_debug template_release; do # Linux
  cmake -S . -B build/$target -G Ninja -DCMAKE_BUILD_TYPE=Release -DGODOTCPP_TARGET=$target
  cmake --build build/$target
done
```
The libraries land in `demo/addons/ansekai/bin`. Windows commands are in the README.

## Test

`godot --headless --path demo --script res://test/local.gd` checks the scripts of the plugin without a server and prints `ok` (run `--import` once before). `demo/test/e2e.gd` runs the plugin against a real server without a screen; the end to end tests of the main Ansekai repo run it when `ANSEKAI_E2E_GODOT` names a Godot binary. Open `demo/` in Godot to play Cube Party by hand with two windows. CI is `.github/workflows/build.yml` (builds every platform, a `v*` tag makes a release).

## Kod stili

godot-cpp karşısında C++17 (bkz. `CMakeLists.txt`), demoda GDScript. C++ projenin adlarını korur (`PascalCase` tipler, `snake_case` fonksiyonlar, sonda `_` olan üyeler), Godot'un kendi istediği yerler hariç (`_bind_methods`, GDScript'e açılan `snake_case` metot adları). Yorumlar nedenini söyleyen düz İngilizce cümlelerdir.

## Yeni özellik nasıl eklenir

Yeni native çağrıyı `src/` içinde metot veya sinyal olarak sar, eklentiye kaydet; gösterilmeye değerse `demo/` içinde kullan. Native SDK'ya ait mantığı buraya koyma.

## Commit mesajları

`tür: yapılan iş`, geçmiş zaman, küçük harf; diğer Ansekai depolarıyla aynı. Mesajı İngilizce yaz. Değişikliğini küçük adımlarla commit et, her commit'te tek fikir olsun.

## Pull request kontrol listesi

- [ ] Derleniyor ve yukarıdaki testler geçiyor (yeni davranış veya düzeltme için test ekle).
- [ ] Yukarıdaki stil kurallarına uyuldu, başlıklar ve dosyalar yalnızca gerekeni include ediyor.
- [ ] Changelog'da `Unreleased` altına bir satır eklendi.
- [ ] Değiştirdiğin modülün rehber sayfası güncellendi (aşağıya bak).
- [ ] Hiçbir sürüm numarası değişmedi, etiket atılmadı.
- [ ] Güvenlik etkisi düşünüldü, bkz. [THREAT_MODEL.md](https://github.com/ansekaihq/Ansekai/blob/main/THREAT_MODEL.md) (Ansekai deposunda; bu depo `SDKs/` içindeyken `../../THREAT_MODEL.md`).
- [ ] Commit mesajları yukarıdaki stile uyuyor.

## Changelog

Her değişiklik `CHANGELOG.md` en üstündeki `## Unreleased` altına bir satır ekler (başlık yoksa en yeni sürümün üstüne oluştur). Kullanıcı için yaz: ne değişti ve ne yapması gerekir, örneğin `- Sync: a ball glued to the feet on the floor goes back to the server.` Satır alanla başlar (`Security:`, `Sync:`, `Docs:`...). Satırlar İngilizce yazılır.

**Kendi başına sürüm yükseltme veya etiket atma.** Sürümleri bakımcı yükseltir ve Unreleased satırlarını yeni bir sürüm bölümünde birleştirir. `package.json`, `CMakeLists.txt` ve benzeri dosyalardaki sürüm numaralarına dokunma.

## Rehber ve nasıl güncellenir

Bu deponun okuma rehberi `guide/` altındadır: bir giriş sayfası ([guide/README.tr.md](guide/README.tr.md)), `guide/en/<modül>/` altında modül başına bir klasör ve `guide/tr/<modül>/` altında Türkçe ikizi, ayrıca her modülün kaynağının yanında `ARCHITECTURE.md` / `ARCHITECTURE.tr.md`. Bir modülü değiştirirsen rehber sayfasını ve mimari dosyasını aynı pull request içinde güncelle, elinden geliyorsa iki dilde (yalnızca birini yazarsan pull request'te belirt). Sade stili koru: nedir, kim kullanır, nereye bakılır, nerede ısırır. Her göreli bağlantının hâlâ bir dosyayı gösterdiğini kontrol et.

## Güvenlik

Tehdit modeli [THREAT_MODEL.md](https://github.com/ansekaihq/Ansekai/blob/main/THREAT_MODEL.md) (Ansekai deposunda; bu depo `SDKs/` içindeyken `../../THREAT_MODEL.md`) içindedir. Güvenlik sorununu herkese açık issue'da değil, Ansekai deposundaki `SECURITY.md` içindeki e-postaya özel olarak bildir.
