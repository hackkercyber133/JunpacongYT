# Workfloow

Pemutar musik tanpa iklan (Flutter, Android). Audio dari YouTube.

## Build
APK dibuild otomatis oleh GitHub Actions (`.github/workflows/build-apk.yml`)
setiap push. Unduh hasilnya di tab Releases.
Folder `android/` sengaja minimal: file Gradle dibuat otomatis saat build.

## Catatan perubahan
- Lirik diambil dari LRCLIB (tanpa server sendiri), berpenanda waktu bila ada.
- Beranda: baris rekomendasi per suasana/genre + "untukmu" dari riwayat putar.
- Jejak tahap terakhir (`lib/crumb.dart`): kalau app berhenti mendadak, tahap
  terakhirnya ditampilkan saat dibuka lagi.
- Dynamic Island: kapsul musik di atas layar saat aplikasi ditinggalkan
  (`android/.../IslandOverlay.kt` menggambar, `lib/island_service.dart`
  mengirim data, `lib/island_screen.dart` pengaturannya). Butuh izin
  "Tampilkan di atas aplikasi lain" (SYSTEM_ALERT_WINDOW).
- Ukuran beranda bisa diatur: Tampilan > Ukuran beranda (judul, kartu,
  daftar). Bawaan sekarang lebih ringkas (80% / 80% / 85%).
- Pemutar baru (`lib/player_screen.dart`): 2 slide. Slide 1 = sampul, atau lirik
  besar kalau tombol lirik (kiri bawah) menyala. Slide 2 = MV (`lib/mv_slide.dart`,
  video dibisukan dan disejajarkan dengan posisi audio). Pil Audio / Video di
  bawah sampul untuk pindah slide.
- Menu titik tiga (`lib/song_menu.dart`): radio, playlist, salin link, kartu lagu,
  lihat artis / album, pustaka, speed dial, unduh (offline), dengar bersama
  (kode), rincian, mode ambient, ekualiser, ekualiser sistem, gaya suara, tempo
  dan nada. Data tambahan di `lib/extras_store.dart`.
- Lirik: lirik berpenanda waktu hanya dipakai kalau durasinya dekat dengan audio
  (selisih <= 6 detik), supaya tidak jalan duluan saat intro. Ada penyetel waktu
  per lagu (ketuk "Lirik dari ..." di slide lirik).

- Pencarian baru (`lib/search_screen.dart`, `lib/ytm_search.dart`): halaman awal
  berisi riwayat cari, Terakhir diputar, Paling sering diputar, Artis favorit,
  dan genre; tab YouTube / Perangkat (lagu terunduh). Hasil dari YouTube Music
  dikelompokkan per jenis (Hasil teratas, Lagu, Video, Album, Artis, Playlist,
  Podcast, Episode, Profil) dengan chip filter. Ketuk album / artis / playlist
  membuka `lib/detail_screen.dart`. Riwayat cari dan hitungan putar disimpan di
  `lib/store.dart`.
- Lirik 2 mode (`lib/lyrics_code.dart`): tombol Lirik 1 / Lirik 2 di atas lirik pemutar.
  Lirik 2 = baris lirik jadi baris kode berwarna yang diketik mengikuti waktu lagu,
  kamera 3D bergeser halus, baris lain pudar dan buram. Sinkron: LRCLIB hanya dipakai
  kalau durasinya selisih <= 3 dtk dari audio, tag kata `<mm:ss>` dan `[offset:]` ditangani,
  penyetel waktu kini juga berlaku di slide kaset dan lembar lirik.

### Lirik 2 (v2: kamera sinematik)
- Kamera menggeser/memiringkan mengikuti kursor ketikan.
- Depth of field: tepi layar buram, fokus tajam di kata yang sedang diketik (aktif jika "Buramkan baris lain" nyala).
- Kilap kaca, vinyet, garis pemindaian, cahaya kursor.
- Kecepatan ketik per kata mengikuti bobot suku kata dan laju nyanyi lagu itu.
