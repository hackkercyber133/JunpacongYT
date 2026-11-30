import 'song.dart';

/// Contoh lagu untuk pratinjau (layar kunci, pengaturan) saat belum ada
/// lagu yang diputar. Tidak dipakai untuk pemutaran sungguhan.
const kMockSongs = <Song>[
  Song(
    id: 'mock-1',
    title: 'Cahaya Pagi',
    artist: 'Auralys Trio',
    thumbnail: '',
    duration: Duration(minutes: 3, seconds: 32),
  ),
  Song(
    id: 'mock-2',
    title: 'Langit Biru Muda',
    artist: 'Senja Kota',
    thumbnail: '',
    duration: Duration(minutes: 4, seconds: 12),
  ),
  Song(
    id: 'mock-3',
    title: 'Jalan Pulang',
    artist: 'Ruang Tamu',
    thumbnail: '',
    duration: Duration(minutes: 3, seconds: 48),
  ),
  Song(
    id: 'mock-4',
    title: 'Hujan di Bulan Juni',
    artist: 'Nada Sunyi',
    thumbnail: '',
    duration: Duration(minutes: 5, seconds: 5),
  ),
  Song(
    id: 'mock-5',
    title: 'Pelan-Pelan',
    artist: 'Kopi Hitam',
    thumbnail: '',
    duration: Duration(minutes: 2, seconds: 59),
  ),
];
