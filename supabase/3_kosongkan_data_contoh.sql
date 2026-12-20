-- KOSONGKAN DATA CONTOH / UJI  (jalankan SEKALI sebelum dipakai sungguhan)
--
-- TIDAK dihapus : struktur database, pengaturan panel (layanan, kategori produk, tampilan, logo, tarif,
--                 ketentuan, wilayah, bantuan, sistem), dan akun Admin.
-- DIHAPUS       : toko, driver, pelanggan, produk, pesanan, saldo, pencairan, chat, ulasan, notifikasi,
--                 banner, log aktivitas, dan SEMUA akun login selain admin.
-- Perintah ini tidak bisa dibatalkan.

truncate table public.pesanan, public.produk, public.dompet_mutasi, public.pencairan,
  public.chat_toko, public.chat_driver, public.pesan_masuk, public.ulasan,
  public.notifikasi, public.spanduk, public.log_audit, public.pengguna
  restart identity;

select setval('awd_seq_pesanan', 2400);          -- pesanan baru mulai dari ORD-2401
alter sequence awd_seq_cust restart with 1;       -- pelanggan baru mulai dari CA1

delete from auth.users where id not in (select user_id from public.admin);

-- Hasil pemeriksaan: semua harus 0, kecuali admin dan pengaturan
select 'pengguna' as tabel, count(*) as jumlah from public.pengguna
union all select 'produk', count(*) from public.produk
union all select 'pesanan', count(*) from public.pesanan
union all select 'banner (spanduk)', count(*) from public.spanduk
union all select 'notifikasi', count(*) from public.notifikasi
union all select 'saldo (dompet_mutasi)', count(*) from public.dompet_mutasi
union all select 'akun login non-admin', count(*) from auth.users where id not in (select user_id from public.admin)
union all select 'admin (tetap ada)', count(*) from public.admin
union all select 'pengaturan (tetap ada)', count(*) from public.pengaturan;
