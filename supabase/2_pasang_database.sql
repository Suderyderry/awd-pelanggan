-- LANGKAH 2 - PASANG database AWD (schema panel + pengaturan + aplikasi Toko + view Pelanggan).
-- Jalankan SETELAH 1_bersihkan_database.sql. Supabase: SQL Editor > New query > Run.

-- =====================================================================
-- BAGIAN A. Skema panel admin (supabase/schema.sql dari repositori awd-admin, tanpa perubahan)
-- =====================================================================
-- Arjawinangun Delivery – Skema database Supabase
-- Jalankan seluruh isi file ini di Supabase: SQL Editor > New query > Run.

-- 1) Tabel admin (siapa yang boleh masuk panel) -------------------------
create table if not exists public.admin (
  user_id uuid primary key references auth.users(id) on delete cascade,
  nama text not null,
  peran text not null check (peran in ('Admin Utama','Operator','Layanan Pelanggan')),
  dibuat_pada timestamptz not null default now()
);

-- 2) Tabel data. Kolom utama dipakai untuk filter/laporan,
--    detail lengkap disimpan di kolom "data" (jsonb).
create table if not exists public.pengguna (
  urut bigint generated always as identity,
  id text primary key,
  tipe text not null check (tipe in ('merchant','driver','customer')),
  nama text not null,
  status text,
  data jsonb not null default '{}',
  diubah_pada timestamptz not null default now()
);
create table if not exists public.produk (
  urut bigint generated always as identity,
  id text primary key,
  merchant_id text not null,
  data jsonb not null default '{}',
  diubah_pada timestamptz not null default now()
);
create table if not exists public.pesanan (
  urut bigint generated always as identity,
  id text primary key,
  status text,
  total integer,
  data jsonb not null default '{}',
  diubah_pada timestamptz not null default now()
);
create table if not exists public.versi_aplikasi (
  tipe text primary key check (tipe in ('merchant','driver','customer')),
  data jsonb not null default '{}',
  diubah_pada timestamptz not null default now()
);
create table if not exists public.spanduk (
  id integer primary key,
  data jsonb not null default '{}',
  diubah_pada timestamptz not null default now()
);
create table if not exists public.notifikasi (
  id integer primary key,
  data jsonb not null default '{}',
  diubah_pada timestamptz not null default now()
);
create table if not exists public.pesan_masuk (
  urut bigint generated always as identity,
  id text primary key,
  data jsonb not null default '{}',
  diubah_pada timestamptz not null default now()
);
create table if not exists public.pengaturan (
  kunci text primary key,
  data jsonb not null default '{}',
  diubah_pada timestamptz not null default now()
);
create table if not exists public.log_audit (
  id bigint generated always as identity primary key,
  admin_id uuid references auth.users(id) on delete set null,
  peran text,
  jam text,
  aksi text not null,
  waktu timestamptz not null default now()
);

create index if not exists produk_merchant_idx on public.produk(merchant_id);
create index if not exists pesanan_status_idx on public.pesanan(status);

-- 3) Penanda waktu ubah otomatis ---------------------------------------
create or replace function public.sentuh() returns trigger
language plpgsql as $$
begin new.diubah_pada = now(); return new; end $$;

do $$
declare t text;
begin
  foreach t in array array['pengguna','produk','pesanan','versi_aplikasi','spanduk','notifikasi','pesan_masuk','pengaturan'] loop
    execute format('drop trigger if exists sentuh on public.%I', t);
    execute format('create trigger sentuh before update on public.%I for each row execute function public.sentuh()', t);
  end loop;
end $$;

-- 4) Keamanan: Row Level Security (RLS) --------------------------------
-- Fungsi pembantu: peran admin yang sedang login (null bila bukan admin)
create or replace function public.peran_admin() returns text
language sql stable security definer set search_path = public as $$
  select peran from public.admin where user_id = auth.uid()
$$;
revoke all on function public.peran_admin() from public;
grant execute on function public.peran_admin() to authenticated;

alter table public.admin enable row level security;
drop policy if exists "admin baca diri sendiri" on public.admin;
create policy "admin baca diri sendiri" on public.admin
  for select to authenticated using (user_id = auth.uid());
-- Tidak ada kebijakan tulis: admin baru ditambahkan lewat SQL Editor (lihat README).

do $$
declare t text;
begin
  -- Tabel yang hanya boleh diubah Admin Utama & Operator
  foreach t in array array['pengguna','produk','pesanan','versi_aplikasi','spanduk','pengaturan'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "baca" on public.%I', t);
    execute format('drop policy if exists "tambah" on public.%I', t);
    execute format('drop policy if exists "ubah" on public.%I', t);
    execute format('drop policy if exists "hapus" on public.%I', t);
    execute format('create policy "baca" on public.%I for select to authenticated using (public.peran_admin() is not null)', t);
    execute format('create policy "tambah" on public.%I for insert to authenticated with check (public.peran_admin() in (''Admin Utama'',''Operator''))', t);
    execute format('create policy "ubah" on public.%I for update to authenticated using (public.peran_admin() in (''Admin Utama'',''Operator'')) with check (public.peran_admin() in (''Admin Utama'',''Operator''))', t);
    execute format('create policy "hapus" on public.%I for delete to authenticated using (public.peran_admin() = ''Admin Utama'')', t);
  end loop;
  -- Tabel yang boleh ditulis semua admin (balas pesan, notifikasi); hapus hanya Admin Utama
  foreach t in array array['notifikasi','pesan_masuk'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "baca" on public.%I', t);
    execute format('drop policy if exists "tambah" on public.%I', t);
    execute format('drop policy if exists "ubah" on public.%I', t);
    execute format('drop policy if exists "hapus" on public.%I', t);
    execute format('create policy "baca" on public.%I for select to authenticated using (public.peran_admin() is not null)', t);
    execute format('create policy "tambah" on public.%I for insert to authenticated with check (public.peran_admin() is not null)', t);
    execute format('create policy "ubah" on public.%I for update to authenticated using (public.peran_admin() is not null) with check (public.peran_admin() is not null)', t);
    execute format('create policy "hapus" on public.%I for delete to authenticated using (public.peran_admin() = ''Admin Utama'')', t);
  end loop;
end $$;

alter table public.log_audit enable row level security;
drop policy if exists "baca" on public.log_audit;
drop policy if exists "tambah" on public.log_audit;
create policy "baca" on public.log_audit for select to authenticated using (public.peran_admin() is not null);
create policy "tambah" on public.log_audit for insert to authenticated
  with check (public.peran_admin() is not null and admin_id = auth.uid());
-- Log audit tidak bisa diubah/dihapus dari klien (sengaja).

-- 5) Realtime untuk pesanan baru (notifikasi transaksi di panel) --------
do $$
begin
  alter publication supabase_realtime add table public.pesanan;
exception when duplicate_object then null;
end $$;

-- =====================================================================
-- BAGIAN B. Pengaturan Menu Layanan, Kategori Produk, Tampilan header, Hak akses menu
-- =====================================================================
insert into public.pengaturan (kunci, data) values
  ('layanan', '{"items": [{"id": "L1", "n": "AWD Food", "ic": "🍜", "img": "", "on": 1}, {"id": "L2", "n": "AWD Warung", "ic": "🏪", "img": "", "on": 1}, {"id": "L3", "n": "AWD Pasar & UMKM", "ic": "🥬", "img": "", "on": 1}, {"id": "L4", "n": "AWD Obat-obatan", "ic": "💊", "img": "", "on": 1}, {"id": "L5", "n": "AWD Kirim", "ic": "📦", "img": "", "on": 1}, {"id": "L6", "n": "AWD Pulsa & Data", "ic": "📱", "img": "", "on": 1}]}'::jsonb),
  ('kategori_produk', '{"items": [{"id": "K1", "n": "Makanan & Minuman Siap Saji", "ic": "🍱", "on": 1}, {"id": "K2", "n": "Makanan & Minuman Kemasan", "ic": "🥤", "on": 1}, {"id": "K3", "n": "Sembako", "ic": "🌾", "on": 1}, {"id": "K4", "n": "Kebutuhan Rumah Tangga", "ic": "🧴", "on": 1}, {"id": "K5", "n": "Kebutuhan Sehari-hari", "ic": "🛒", "on": 1}, {"id": "K6", "n": "Obat-obatan", "ic": "💊", "on": 1}, {"id": "K7", "n": "Lainnya", "ic": "📦", "on": 1}]}'::jsonb),
  ('tampilan_customer', '{"tpl": "gradien", "logo": "", "bg": "", "so": 1, "h": 170, "ls": 64, "lp": "kiri", "ns": 24, "nf": "bulat", "sr": 1, "nama": "Arjawinangun Delivery", "sl": "Cepat • Aman • Terpercaya", "c1": "#2563eb", "c2": "#0ea5e9", "nc": "#ffffff", "ph": "Cari warung, kategori, atau desa..."}'::jsonb),
  ('tampilan_merchant', '{"tpl": "gradien", "logo": "", "bg": "", "so": 1, "h": 150, "ls": 64, "lp": "kiri", "ns": 24, "nf": "bulat", "sr": 1, "nama": "AWD Toko", "sl": "Kelola toko dan pesananmu", "c1": "#FFC400", "c2": "#FFA000", "nc": "#16130a", "ph": "Cari pesanan atau produk..."}'::jsonb),
  ('tampilan_driver', '{"tpl": "gradien", "logo": "", "bg": "", "so": 1, "h": 140, "ls": 64, "lp": "kiri", "ns": 24, "nf": "bulat", "sr": 0, "nama": "AWD Driver", "sl": "Antar cepat, aman, terpercaya", "c1": "#15803d", "c2": "#22c55e", "nc": "#ffffff", "ph": "Cari pesanan..."}'::jsonb)
on conflict (kunci) do nothing;

-- Aplikasi & website boleh MEMBACA kunci-kunci ini saja. Menulis tetap hanya Admin Utama & Operator.
drop policy if exists "baca publik konfigurasi" on public.pengaturan;
create policy "baca publik konfigurasi" on public.pengaturan
  for select to anon, authenticated
  using (kunci in ('layanan','kategori_produk','tampilan_customer','tampilan_merchant','tampilan_driver','tarif','ketentuan_driver','logo','bantuan','wilayah'));
grant select on public.pengaturan to anon, authenticated;

-- Hanya Admin Utama yang boleh mengubah hak akses menu
drop policy if exists "akses_menu tambah" on public.pengaturan;
drop policy if exists "akses_menu ubah" on public.pengaturan;
drop policy if exists "akses_menu hapus" on public.pengaturan;
create policy "akses_menu tambah" on public.pengaturan as restrictive for insert to authenticated
  with check (kunci <> 'akses_menu' or public.peran_admin() = 'Admin Utama');
create policy "akses_menu ubah" on public.pengaturan as restrictive for update to authenticated
  using (kunci <> 'akses_menu' or public.peran_admin() = 'Admin Utama')
  with check (kunci <> 'akses_menu' or public.peran_admin() = 'Admin Utama');
create policy "akses_menu hapus" on public.pengaturan as restrictive for delete to authenticated
  using (kunci <> 'akses_menu' or public.peran_admin() = 'Admin Utama');

-- Realtime: aplikasi memperbarui tampilan otomatis saat admin menyimpan
do $$ begin alter publication supabase_realtime add table public.pengaturan;
exception when duplicate_object then null; end $$;

-- =====================================================================
-- BAGIAN C. Aplikasi Toko (merchant)
-- Bentuk data mengikuti panel: pengguna.data = {id,t,name,sub,area,n,r,s,adr,hp,plate,jn,x},
-- produk.data = {id,n,k,h,st,on,kd,d,img,dc,dt,dv,dm}, pesanan.data = {id,c,m,d,s,p,...}.
-- Status toko di panel: Buka | Tutup | Ditangguhkan (toko baru mulai dari Ditangguhkan sampai admin mengaktifkan).
-- =====================================================================
alter table public.pengguna add column if not exists auth_id uuid unique references auth.users(id) on delete set null;

create or replace function public.merchant_saya() returns text
language sql stable security definer set search_path = public as $$
  select id from public.pengguna where auth_id = auth.uid() and tipe = 'merchant' and status in ('Buka','Tutup')
$$;
create or replace function public.merchant_nama() returns text
language sql stable security definer set search_path = public as $$
  select nama from public.pengguna where auth_id = auth.uid() and tipe = 'merchant' and status in ('Buka','Tutup')
$$;
revoke all on function public.merchant_saya(), public.merchant_nama() from public;
grant execute on function public.merchant_saya(), public.merchant_nama() to authenticated;

drop policy if exists "merchant baca diri sendiri" on public.pengguna;
create policy "merchant baca diri sendiri" on public.pengguna for select to authenticated using (auth_id = auth.uid());

drop policy if exists "merchant baca produk" on public.produk;
drop policy if exists "merchant tambah produk" on public.produk;
drop policy if exists "merchant ubah produk" on public.produk;
drop policy if exists "merchant hapus produk" on public.produk;
create policy "merchant baca produk" on public.produk for select to authenticated using (merchant_id = public.merchant_saya());
create policy "merchant tambah produk" on public.produk for insert to authenticated with check (merchant_id = public.merchant_saya());
create policy "merchant ubah produk" on public.produk for update to authenticated using (merchant_id = public.merchant_saya()) with check (merchant_id = public.merchant_saya());
create policy "merchant hapus produk" on public.produk for delete to authenticated using (merchant_id = public.merchant_saya());

-- Pesanan milik toko: dicocokkan lewat id toko (data.merchant_id) atau nama toko (data.m, seperti di panel)
drop policy if exists "merchant baca pesanan" on public.pesanan;
create policy "merchant baca pesanan" on public.pesanan for select to authenticated
  using ((data->>'merchant_id' = public.merchant_saya() or data->>'mid' = public.merchant_saya()) or data->>'m' = public.merchant_nama());

create or replace function public.daftar_merchant(p_nama text, p_hp text) returns void
language plpgsql security definer set search_path = public as $$
declare v_id text; v_email text;
begin
  if auth.uid() is null then raise exception 'Belum masuk'; end if;
  if exists (select 1 from public.pengguna where auth_id = auth.uid()) then return; end if;
  select email into v_email from auth.users where id = auth.uid();
  select 'M' || (coalesce(max(nullif(regexp_replace(id, '\D', '', 'g'), '')::bigint), 0) + 1) into v_id from public.pengguna;
  insert into public.pengguna (id, tipe, nama, status, data, auth_id) values (
    v_id, 'merchant', p_nama, 'Ditangguhkan',
    jsonb_build_object('id', v_id, 't', 'merchant', 'name', p_nama, 'sub', p_nama, 'area', '', 'n', 0, 'r', '0.0',
      's', 'Ditangguhkan', 'adr', '', 'hp', coalesce(p_hp, ''), 'plate', '', 'jn', to_char(now(), 'Mon YYYY'),
      'x', jsonb_build_object('email', coalesce(v_email, ''), 'login', 'Kata sandi', 'gps', '', 'kat', 'Makanan',
        'jam', '07.00-21.00', 'ktp', '', 'ktpf', '', 'bank', '', 'rek', '', 'an', '')),
    auth.uid());
end $$;

create or replace function public.toko_set_buka(p_buka boolean) returns void
language sql security definer set search_path = public as $$
  update public.pengguna
     set status = case when p_buka then 'Buka' else 'Tutup' end,
         data = data || jsonb_build_object('s', case when p_buka then 'Buka' else 'Tutup' end)
   where auth_id = auth.uid() and tipe = 'merchant' and status in ('Buka','Tutup')
$$;

-- Alur status pesanan di panel: Baru -> Diproses -> Diantar -> Selesai (Dibatalkan).
create or replace function public.toko_ubah_status(p_id text, p_status text) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.pesanan set status = p_status, data = data || jsonb_build_object('s', p_status)
   where id = p_id
     and ((data->>'merchant_id' = public.merchant_saya() or data->>'mid' = public.merchant_saya()) or data->>'m' = public.merchant_nama())
     and ((p_status = 'Diproses' and status = 'Baru') or (p_status = 'Dibatalkan' and status in ('Baru','Diproses')));
  if not found then raise exception 'Pesanan tidak ditemukan atau status tidak bisa diubah'; end if;
end $$;

create or replace function public.toko_pesanan_siap(p_id text) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.pesanan set data = data || jsonb_build_object('siap', 1)
   where id = p_id and status = 'Diproses'
     and ((data->>'merchant_id' = public.merchant_saya() or data->>'mid' = public.merchant_saya()) or data->>'m' = public.merchant_nama());
  if not found then raise exception 'Pesanan tidak ditemukan'; end if;
end $$;

revoke all on function public.daftar_merchant(text,text), public.toko_set_buka(boolean),
  public.toko_ubah_status(text,text), public.toko_pesanan_siap(text) from public;
grant execute on function public.daftar_merchant(text,text), public.toko_set_buka(boolean),
  public.toko_ubah_status(text,text), public.toko_pesanan_siap(text) to authenticated;

-- =====================================================================
-- BAGIAN D. Aplikasi Pelanggan (AWD Pelanggan v5): view baca-saja + fungsi daftar/pesan/riwayat/lacak + ulasan
-- (dari awd-supabase-sesuaikan-panel.sql, disesuaikan: diskon produk dan skema tabel panel)
-- =====================================================================
-- =====================================================================
--  AWD Pelanggan <-> Panel Admin AWD  (menyesuaikan database yang SUDAH ADA)
--  Tabel panel yang dipakai apa adanya: pengguna, produk, pesanan,
--  spanduk, versi_aplikasi, pengaturan, admin  (kolom: id, ..., data jsonb, urut).
--  Skrip ini TIDAK mengubah tabel-tabel itu. Yang ditambahkan:
--    - view baca-saja untuk aplikasi pelanggan (awd_toko, awd_produk, ...)
--    - fungsi (RPC) untuk daftar, simpan alamat, buat pesanan, riwayat, lacak
--    - tabel baru "ulasan"
--  Aman dijalankan ulang. Jalankan di Supabase > SQL Editor.
-- =====================================================================

create or replace function awd_int(t text) returns int language sql immutable
  as $$ select case when t ~ '^[0-9]{1,9}$' then t::int end $$;

create or replace function awd_is_admin() returns boolean language sql security definer stable set search_path = public
  as $$ select exists (select 1 from admin where user_id = auth.uid()) $$;

-- ---------- 1) View untuk aplikasi pelanggan (hanya kolom yang aman) ----------
create or replace view awd_toko as
select p.id, p.nama, p.status,
       p.data->>'adr'  as alamat,  p.data->>'area' as wilayah,  p.data->>'logo' as foto,
       p.data->>'r'    as rating,
       p.data->'x'->>'kat'  as kategori,   -- Kategori usaha
       p.data->'x'->>'lay'  as layanan,    -- Layanan di aplikasi pelanggan (nama layanan)
       p.data->'x'->>'desc' as deskripsi,  -- Keterangan toko
       awd_int(p.data->'x'->>'fee') as ongkir,
       awd_int(p.data->'x'->>'eta') as eta,
       p.urut
from pengguna p
where p.tipe = 'merchant' and lower(p.status) = 'buka';

create or replace view awd_produk as
select pr.id, pr.merchant_id,
       pr.data->>'n' as nama, pr.data->>'k' as kategori,
       awd_int(pr.data->>'h') as harga, awd_int(pr.data->>'st') as stok,
       pr.data->>'img' as img, pr.data->>'d' as d, pr.urut,
       coalesce(awd_int(pr.data->>'dc'),0) as dc, pr.data->>'dt' as dt,
       coalesce(awd_int(pr.data->>'dv'),0) as dv, coalesce(awd_int(pr.data->>'dm'),0) as dm
from produk pr join awd_toko t on t.id = pr.merchant_id
where coalesce(pr.data->>'on','1') in ('1','true') and coalesce(awd_int(pr.data->>'st'),0) > 0;

create or replace view awd_spanduk as
select s.id, s.data->>'n' as judul, s.data->>'ds' as ds, s.data->>'img' as img, s.data->>'link' as link
from spanduk s
where coalesce(s.data->>'on','1') in ('1','true')
  and coalesce(s.data->>'app','Pelanggan') in ('Pelanggan','Semua')
  and (coalesce(s.data->>'st','') = '' or (s.data->>'st') <= to_char(current_date,'YYYY-MM-DD'))
  and (coalesce(s.data->>'en','') = '' or (s.data->>'en') >= to_char(current_date,'YYYY-MM-DD'))
order by s.id;

create or replace view awd_versi as select v.data from versi_aplikasi v where v.tipe = 'customer';
create or replace view awd_pengaturan as select g.kunci, g.data from pengaturan g
where g.kunci in ('layanan','kategori_produk','tampilan_customer','tampilan_merchant','tampilan_driver','logo','bantuan','wilayah');

grant select on awd_toko, awd_produk, awd_spanduk, awd_versi, awd_pengaturan to anon, authenticated;

-- ---------- 2) Fungsi untuk pelanggan (SECURITY DEFINER, wajib login) ----------
create sequence if not exists awd_seq_cust;
create sequence if not exists awd_seq_pesanan;
do $s$ declare m int; begin
  select coalesce(max(awd_int(substring(id from 5))), 2400) into m from pesanan where id ~ '^ORD-[0-9]+$';
  perform setval('awd_seq_pesanan', greatest(m, 2400));
end $s$;

create or replace function awd_daftar(p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); nid text; d jsonb; bln text[] := array['Jan','Feb','Mar','Apr','Mei','Jun','Jul','Agu','Sep','Okt','Nov','Des'];
begin
  if u is null then raise exception 'Harus masuk dulu'; end if;
  select data into d from pengguna where tipe='customer' and data->'x'->>'uid' = u::text limit 1;
  if d is not null then return d; end if;
  if coalesce(p->>'hp','') !~ '^08[0-9]{8,12}$' then raise exception 'Nomor HP tidak valid'; end if;
  if coalesce(trim(p->>'nama'),'') = '' then raise exception 'Nama wajib diisi'; end if;
  if exists (select 1 from pengguna where tipe='customer' and regexp_replace(data->>'hp','[^0-9]','','g') = p->>'hp') then
    raise exception 'Nomor sudah terdaftar'; end if;
  nid := 'CA' || nextval('awd_seq_cust');
  d := jsonb_build_object('id',nid,'t','customer','name',trim(p->>'nama'),'sub',p->>'hp','area','','n',0,'r','5.0','s','Aktif',
        'adr','','hp',p->>'hp','plate','','jn', bln[extract(month from now())::int] || ' ' || extract(year from now())::int,
        'x', jsonb_build_object('email',coalesce(p->>'email',''),'login','Kata sandi','gps','','pay','COD (bayar di tempat)','uid',u::text),
        'photo', coalesce(p->>'foto',''), 'alamat','[]'::jsonb);
  insert into pengguna(id,tipe,nama,status,data,auth_id) values (nid,'customer',trim(p->>'nama'),'Aktif',d,u);
  return d;
end $$;

create or replace function awd_profil() returns jsonb language sql security definer stable set search_path = public as $$
  select data from pengguna where tipe='customer' and data->'x'->>'uid' = auth.uid()::text limit 1 $$;

create or replace function awd_simpan_alamat(a jsonb) returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or jsonb_typeof(a) <> 'array' or jsonb_array_length(a) > 10 then raise exception 'Data alamat tidak valid'; end if;
  update pengguna set data = (data || jsonb_build_object('alamat',a,'adr',coalesce(a->0->>'street',''),'area',coalesce(a->0->>'desa','')))
        || jsonb_build_object('x', (data->'x') || jsonb_build_object('gps', coalesce(a->0->>'lat','') || ', ' || coalesce(a->0->>'lng','')))
  where tipe='customer' and data->'x'->>'uid' = auth.uid()::text;
end $$;

create or replace function awd_pesan(p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); c pengguna%rowtype; t awd_toko%rowtype; pr awd_produk%rowtype; it jsonb;
  lay text := coalesce(p->>'layanan','order'); sub int := 0; fee int := 0; sf int := 0; q int; per int; lst jsonb := '[]'::jsonb;
  oid text; d jsonb; tot int; mname text; mid text := null; amt int;
begin
  if u is null then raise exception 'Harus masuk dulu'; end if;
  select * into c from pengguna where tipe='customer' and data->'x'->>'uid' = u::text limit 1;
  if not found then raise exception 'Akun pelanggan tidak ditemukan'; end if;
  if lower(c.status) <> 'aktif' then raise exception 'Akun belum aktif atau diblokir'; end if;
  if lay = 'order' then
    select * into t from awd_toko where id = p->>'merchant_id';
    if not found then raise exception 'Toko tidak tersedia'; end if;
    fee := coalesce(t.ongkir,5000); sf := 1500; mname := t.nama; mid := t.id;
    for it in select * from jsonb_array_elements(coalesce(p->'items','[]'::jsonb)) loop
      q := greatest(1, least(50, coalesce(awd_int(it->>'qty'),1)));
      select * into pr from awd_produk where id = it->>'produk_id' and merchant_id = t.id;
      if not found then raise exception 'Produk tidak tersedia'; end if;
      if pr.stok < q then raise exception 'Stok % tidak cukup', pr.nama; end if;
      -- Diskon produk (panel/Aplikasi Toko): berlaku bila jumlah dibeli >= Minimal Jumlah Pembelian (pcs)
      per := 0;
      if pr.dc = 1 and pr.dv > 0 and q >= pr.dm then
        if pr.dt = 'Rp' then per := least(pr.dv, pr.harga);
        else per := round(pr.harga * least(pr.dv, 100) / 100.0)::int; end if;
      end if;
      sub := sub + (pr.harga - per) * q;
      lst := lst || jsonb_build_object('id',pr.id,'n',pr.nama,'h',pr.harga - per,'h0',pr.harga,'q',q);
      update produk set data = jsonb_set(data,'{st}', to_jsonb(greatest(0, coalesce(awd_int(data->>'st'),0) - q))) where id = pr.id;
    end loop;
    if jsonb_array_length(lst) = 0 then raise exception 'Keranjang kosong'; end if;
  elsif lay in ('kirim','pulsa') then
    amt := awd_int(p->>'total');
    if amt is null or amt < 1000 or amt > 1000000 then raise exception 'Nominal tidak valid'; end if;
    mname := left(coalesce(p->>'nama', case when lay='kirim' then 'AWD Kirim' else 'AWD Pulsa & Data' end),80);
    if lay = 'kirim' then fee := amt; else sub := amt; end if;
    lst := jsonb_build_array(jsonb_build_object('n',mname,'h',amt,'q',1));
  else raise exception 'Layanan tidak dikenal'; end if;
  tot := sub + fee + sf; oid := 'ORD-' || nextval('awd_seq_pesanan');
  d := jsonb_build_object('id',oid,'c',c.nama,'m',mname,'d','','s','Baru','p',tot,'cid',u::text,'cust',c.id,'hp',c.data->>'hp','mid',mid,'svc',lay,
        'items',lst,'sub',sub,'fee',fee,'sf',sf,'pay',coalesce(p->>'metode','cod'),'adr',coalesce(p->'alamat','{}'::jsonb),
        'note',left(coalesce(p->>'catatan',''),200),'at',to_char(now() at time zone 'Asia/Jakarta','YYYY-MM-DD"T"HH24:MI'));
  insert into pesanan(id,status,total,data) values (oid,'Baru',tot,d);
  return d;
end $$;

create or replace function awd_pesanan_saya() returns jsonb language sql security definer stable set search_path = public as $$
  select coalesce(jsonb_agg(x.data order by x.urut desc),'[]'::jsonb)
  from (select data, urut from pesanan where data->>'cid' = auth.uid()::text order by urut desc limit 50) x $$;

-- Titik lokasi "lat, lng" (teks di panel) -> {lat,lng}; null bila tidak valid
create or replace function awd_ll(t text) returns jsonb language sql immutable as $$
  select case when t ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*,\s*-?[0-9]+(\.[0-9]+)?\s*$'
    then jsonb_build_object('lat', split_part(t, ',', 1)::numeric, 'lng', trim(split_part(t, ',', 2))::numeric) end $$;

-- Pelacakan: status, nama driver, dan titik lokasi driver / toko / tujuan untuk peta di aplikasi
create or replace function awd_lacak(pid text) returns jsonb language sql security definer stable set search_path = public as $$
  select jsonb_build_object('s', o.data->>'s', 'd', coalesce(o.data->>'d',''),
    'drv',  (select awd_ll(p.data->'x'->>'gps') from pengguna p where p.tipe = 'driver' and (p.id = o.data->>'did' or p.nama = o.data->>'d') limit 1),
    'drvinfo', (select jsonb_build_object('nama', p.nama, 'kendaraan', p.data->>'sub', 'plat', p.data->>'plate', 'foto_path', p.data->'x'->>'foto_path')
                  from pengguna p where p.tipe = 'driver' and coalesce(o.data->>'d','') <> '' and (p.id = o.data->>'did' or p.nama = o.data->>'d') limit 1),
    'toko', (select awd_ll(p.data->'x'->>'gps') from pengguna p where p.id = o.data->>'mid'),
    'tujuan', case when (o.data->'adr'->>'lat') ~ '^-?[0-9.]+$' and (o.data->'adr'->>'lng') ~ '^-?[0-9.]+$'
      then jsonb_build_object('lat', (o.data->'adr'->>'lat')::numeric, 'lng', (o.data->'adr'->>'lng')::numeric) end)
  from pesanan o where o.id = pid and o.data->>'cid' = auth.uid()::text $$;

revoke all on function awd_daftar(jsonb), awd_profil(), awd_simpan_alamat(jsonb), awd_pesan(jsonb), awd_pesanan_saya(), awd_lacak(text) from public, anon;
grant execute on function awd_daftar(jsonb), awd_profil(), awd_simpan_alamat(jsonb), awd_pesan(jsonb), awd_pesanan_saya(), awd_lacak(text) to authenticated;

-- ---------- 3) Ulasan (belum ada di panel) ----------
create table if not exists ulasan (
  id bigint generated always as identity primary key,
  pengguna_uid uuid not null default auth.uid(),
  produk_id text, pesanan_id text, nama_pengulas text,
  bintang int not null check (bintang between 1 and 5), komentar text,
  dibuat_pada timestamptz not null default now());
alter table ulasan enable row level security;
drop policy if exists p_ulasan_baca on ulasan;  create policy p_ulasan_baca on ulasan for select using (true);
drop policy if exists p_ulasan_tulis on ulasan; create policy p_ulasan_tulis on ulasan for insert to authenticated with check (pengguna_uid = auth.uid());
drop policy if exists p_ulasan_adm on ulasan;   create policy p_ulasan_adm on ulasan for delete using (awd_is_admin());

-- ---------- 4) Pemeriksaan keamanan (jalankan terpisah, lihat hasilnya) ----------
-- Pelanggan login memakai Supabase Auth yang sama dengan admin, sehingga role "authenticated" juga
-- dimiliki pelanggan. Pastikan TIDAK ADA policy tabel panel yang hanya memeriksa "authenticated":
--   select tablename, policyname, roles, cmd, qual, with_check from pg_policies where schemaname = 'public' order by 1;
-- Policy tabel panel harus memeriksa tabel admin, misalnya:  exists (select 1 from admin where user_id = auth.uid())

-- ---------- 4) Notifikasi (lonceng): pengumuman/promo dari panel (Notifikasi & Pesan) ----------
create or replace view awd_notif as
select n.id, n.data->>'ti' as judul, n.data->>'tm' as waktu, n.data->>'to' as untuk
from notifikasi n where n.data->>'to' in ('Semua pengguna','Pelanggan');
grant select on awd_notif to anon, authenticated;

-- ---------- 5) Chat pelanggan <-> toko ----------
create table if not exists chat_toko (
  id bigint generated always as identity primary key,
  merchant_id text not null,
  cust_uid uuid not null,
  cust_nama text,
  dari text not null check (dari in ('pelanggan','toko')),
  isi text not null check (length(isi) between 1 and 500),
  dibaca boolean not null default false,
  dibuat_pada timestamptz not null default now());
create index if not exists chat_toko_idx on chat_toko (merchant_id, cust_uid, id);
alter table chat_toko enable row level security;
drop policy if exists chat_admin_baca on chat_toko;      create policy chat_admin_baca on chat_toko for select to authenticated using (public.peran_admin() is not null);
drop policy if exists chat_pelanggan_baca on chat_toko;  create policy chat_pelanggan_baca on chat_toko for select to authenticated using (cust_uid = auth.uid());
drop policy if exists chat_toko_baca on chat_toko;       create policy chat_toko_baca on chat_toko for select to authenticated using (merchant_id = public.merchant_saya());
-- Menulis hanya lewat fungsi di bawah (tidak ada kebijakan insert/update langsung).
do $$ begin alter publication supabase_realtime add table public.chat_toko;
exception when duplicate_object then null; end $$;

create or replace function awd_chat_kirim(p_merchant text, p_isi text) returns void language plpgsql security definer set search_path = public as $$
declare v_nama text;
begin
  if auth.uid() is null then raise exception 'Harus masuk dulu'; end if;
  if coalesce(trim(p_isi),'') = '' then raise exception 'Pesan kosong'; end if;
  if not exists (select 1 from awd_toko where id = p_merchant) then raise exception 'Toko tidak ditemukan'; end if;
  select nama into v_nama from pengguna where tipe = 'customer' and data->'x'->>'uid' = auth.uid()::text limit 1;
  insert into chat_toko (merchant_id, cust_uid, cust_nama, dari, isi)
  values (p_merchant, auth.uid(), coalesce(v_nama,'Pelanggan'), 'pelanggan', left(trim(p_isi), 500));
end $$;

create or replace function awd_chat_baca(p_merchant text) returns jsonb language plpgsql security definer set search_path = public as $$
begin
  update chat_toko set dibaca = true where merchant_id = p_merchant and cust_uid = auth.uid() and dari = 'toko' and not dibaca;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'dari', dari, 'isi', isi,
            'at', to_char(dibuat_pada at time zone 'Asia/Jakarta', 'HH24:MI')) order by id)
          from (select * from chat_toko where merchant_id = p_merchant and cust_uid = auth.uid() order by id desc limit 100) x), '[]'::jsonb);
end $$;

create or replace function awd_chat_daftar() returns jsonb language sql security definer stable set search_path = public as $$
  select coalesce(jsonb_agg(t.x order by (t.x->>'id')::bigint desc), '[]'::jsonb) from (
    select jsonb_build_object('mid', c.merchant_id, 'nama', coalesce((select nama from pengguna where id = c.merchant_id), 'Toko'),
             'isi', c.isi, 'dari', c.dari, 'id', c.id,
             'belum', (select count(*) from chat_toko z where z.merchant_id = c.merchant_id and z.cust_uid = auth.uid() and z.dari = 'toko' and not z.dibaca)) as x
    from chat_toko c
    where c.id in (select max(id) from chat_toko where cust_uid = auth.uid() group by merchant_id)) t $$;

-- Sisi toko (Aplikasi Toko)
create or replace function toko_chat_daftar() returns jsonb language sql security definer stable set search_path = public as $$
  select coalesce(jsonb_agg(t.x order by (t.x->>'id')::bigint desc), '[]'::jsonb) from (
    select jsonb_build_object('cust', c.cust_uid, 'nama', coalesce(c.cust_nama,'Pelanggan'), 'isi', c.isi, 'dari', c.dari, 'id', c.id,
             'belum', (select count(*) from chat_toko z where z.merchant_id = c.merchant_id and z.cust_uid = c.cust_uid and z.dari = 'pelanggan' and not z.dibaca)) as x
    from chat_toko c
    where c.merchant_id = public.merchant_saya()
      and c.id in (select max(id) from chat_toko where merchant_id = public.merchant_saya() group by cust_uid)) t $$;

create or replace function toko_chat_baca(p_cust uuid) returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if public.merchant_saya() is null then raise exception 'Toko belum aktif'; end if;
  update chat_toko set dibaca = true where merchant_id = public.merchant_saya() and cust_uid = p_cust and dari = 'pelanggan' and not dibaca;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'dari', dari, 'isi', isi,
            'at', to_char(dibuat_pada at time zone 'Asia/Jakarta', 'HH24:MI')) order by id)
          from (select * from chat_toko where merchant_id = public.merchant_saya() and cust_uid = p_cust order by id desc limit 100) x), '[]'::jsonb);
end $$;

create or replace function toko_chat_kirim(p_cust uuid, p_isi text) returns void language plpgsql security definer set search_path = public as $$
begin
  if public.merchant_saya() is null then raise exception 'Toko belum aktif'; end if;
  if coalesce(trim(p_isi),'') = '' then raise exception 'Pesan kosong'; end if;
  if not exists (select 1 from chat_toko where merchant_id = public.merchant_saya() and cust_uid = p_cust) then
    raise exception 'Percakapan tidak ditemukan'; end if;
  insert into chat_toko (merchant_id, cust_uid, cust_nama, dari, isi)
  values (public.merchant_saya(), p_cust,
          (select cust_nama from chat_toko where merchant_id = public.merchant_saya() and cust_uid = p_cust limit 1),
          'toko', left(trim(p_isi), 500));
end $$;

revoke all on function awd_chat_kirim(text,text), awd_chat_baca(text), awd_chat_daftar(),
  toko_chat_daftar(), toko_chat_baca(uuid), toko_chat_kirim(uuid,text) from public, anon;
grant execute on function awd_chat_kirim(text,text), awd_chat_baca(text), awd_chat_daftar(),
  toko_chat_daftar(), toko_chat_baca(uuid), toko_chat_kirim(uuid,text) to authenticated;

-- =====================================================================
-- BAGIAN E. AWD Toko (aplikasi Android toko/mitra): fungsi awd_mitra_*, pencairan dana, foto produk
-- Status toko di panel: Buka | Tutup | Ditangguhkan (toko baru = Ditangguhkan; aplikasi menampilkannya
-- sebagai "Menunggu persetujuan admin"). Admin mengaktifkan dengan mengubah status menjadi Tutup/Buka.
-- Status pesanan di panel: Baru | Diproses | Diantar | Selesai | Dibatalkan (aplikasi memakai "Batal").
-- =====================================================================
create table if not exists pencairan (
  id bigint generated always as identity primary key,
  merchant_id text not null,
  jumlah integer not null check (jumlah > 0),
  bank text, no_rek text, atas_nama text,
  status text not null default 'Menunggu' check (status in ('Menunggu','Disetujui','Ditolak')),
  dibuat_pada timestamptz not null default now());
alter table pencairan enable row level security;
drop policy if exists pencairan_admin_baca on pencairan;
create policy pencairan_admin_baca on pencairan for select to authenticated using (public.peran_admin() is not null);
drop policy if exists pencairan_admin_ubah on pencairan;
create policy pencairan_admin_ubah on pencairan for update to authenticated
  using (public.peran_admin() in ('Admin Utama','Operator')) with check (public.peran_admin() in ('Admin Utama','Operator'));
-- Toko mengajukan lewat fungsi awd_mitra_cair (tidak ada kebijakan tulis langsung).

create or replace function awd_mitra_id() returns text language sql stable security definer set search_path = public as $$
  select id from pengguna where auth_id = auth.uid() and tipe = 'merchant' limit 1 $$;

-- Pesanan milik toko: lewat id toko (data.mid) atau nama toko (data.m, pesanan buatan panel)
create or replace function awd_mitra_milik(d jsonb) returns boolean language sql stable security definer set search_path = public as $$
  select awd_mitra_id() is not null and (d->>'mid' = awd_mitra_id()
    or d->>'m' = (select nama from pengguna where id = awd_mitra_id())) $$;

-- Bentuk pesanan untuk aplikasi Toko (status Dibatalkan -> Batal, alamat menjadi satu teks)
create or replace function awd_mitra_ord(d jsonb) returns jsonb language sql immutable as $$
  select d || jsonb_build_object(
    's', case d->>'s' when 'Dibatalkan' then 'Batal' else d->>'s' end,
    'adr', case when jsonb_typeof(d->'adr') = 'object' then jsonb_build_object(
              'alamat', coalesce(nullif(concat_ws(', ', nullif(d->'adr'->>'street',''), nullif(d->'adr'->>'desa',''), nullif(d->'adr'->>'kec','')), ''), d->'adr'->>'alamat', d->'adr'->>'label', ''),
              'lat', d->'adr'->'lat', 'lng', d->'adr'->'lng')
           when jsonb_typeof(d->'adr') = 'string' then jsonb_build_object('alamat', d->>'adr')
           else jsonb_build_object('alamat', '') end) $$;

create or replace function awd_mitra_profil() returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', p.id, 'nama', p.nama,
    'status', case when p.status in ('Buka','Tutup') then p.status else 'Menunggu' end,
    'buka', p.status = 'Buka', 'lay', p.data->'x'->>'lay', 'kat', p.data->'x'->>'kat', 'adr', p.data->>'adr',
    'hp', p.data->>'hp', 'pemilik', p.data->>'sub', 'logo', coalesce(p.data->>'logo',''),
    'jam', coalesce(p.data->'x'->'jamo', jsonb_build_object('auto', false, 'buka', '08:00', 'tutup', '21:00')))
  from pengguna p where p.auth_id = auth.uid() and p.tipe = 'merchant' limit 1 $$;

create or replace function awd_mitra_daftar(a jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare v_id text; v_email text; v_nama text := left(trim(coalesce(a->>'nama','')), 80);
begin
  if auth.uid() is null then raise exception 'Harus masuk dulu'; end if;
  if awd_mitra_id() is not null then return awd_mitra_profil(); end if;
  if v_nama = '' then raise exception 'Nama toko wajib diisi'; end if;
  select email into v_email from auth.users where id = auth.uid();
  if v_email like '%@toko.awd.app' then v_email := ''; end if;   -- login lewat nomor HP: email buatan tidak ditampilkan
  select 'M' || (coalesce(max(nullif(regexp_replace(id, '\D', '', 'g'), '')::bigint), 0) + 1) into v_id from pengguna;
  insert into pengguna (id, tipe, nama, status, data, auth_id) values (v_id, 'merchant', v_nama, 'Ditangguhkan',
    jsonb_build_object('id', v_id, 't', 'merchant', 'name', v_nama, 'sub', left(coalesce(a->>'pemilik',''), 80), 'area', '', 'n', 0, 'r', '0.0',
      's', 'Ditangguhkan', 'adr', left(coalesce(a->>'adr',''), 200), 'hp', left(coalesce(a->>'hp',''), 20), 'plate', '',
      'jn', to_char(now(), 'Mon YYYY'),
      'x', jsonb_build_object('email', coalesce(v_email,''), 'login', 'Kata sandi', 'gps', '', 'kat', left(coalesce(a->>'kat',''), 60),
        'lay', left(coalesce(a->>'lay',''), 60), 'desc', '', 'fee', '', 'eta', '', 'jam', '08.00-21.00',
        'ktp', '', 'ktpf', '', 'bank', '', 'rek', '', 'an', '')),
    auth.uid());
  return awd_mitra_profil();
end $$;

create or replace function awd_mitra_simpan_toko(a jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare r pengguna%rowtype; d jsonb; x jsonb; v_st text;
begin
  select * into r from pengguna where auth_id = auth.uid() and tipe = 'merchant' for update;
  if not found then raise exception 'Toko tidak ditemukan'; end if;
  d := r.data; x := coalesce(d->'x', '{}'::jsonb); v_st := r.status;
  if a ? 'nama' and trim(coalesce(a->>'nama','')) <> '' then d := d || jsonb_build_object('name', left(trim(a->>'nama'), 80)); end if;
  if a ? 'adr'  then d := d || jsonb_build_object('adr', left(coalesce(a->>'adr',''), 200)); end if;
  if a ? 'hp'   then d := d || jsonb_build_object('hp', left(coalesce(a->>'hp',''), 20)); end if;
  if a ? 'logo' then d := d || jsonb_build_object('logo', a->>'logo'); end if;
  if a ? 'kat'  then x := x || jsonb_build_object('kat', left(coalesce(a->>'kat',''), 60)); end if;
  if a ? 'jam' and jsonb_typeof(a->'jam') = 'object' then
    x := x || jsonb_build_object('jamo', a->'jam',
           'jam', replace(coalesce(a->'jam'->>'buka','08:00'), ':', '.') || '-' || replace(coalesce(a->'jam'->>'tutup','21:00'), ':', '.'));
  end if;
  if a ? 'buka' and r.status in ('Buka','Tutup') then
    v_st := case when (a->>'buka')::boolean then 'Buka' else 'Tutup' end;
    d := d || jsonb_build_object('s', v_st);
  end if;
  update pengguna set nama = coalesce(nullif(left(trim(coalesce(a->>'nama','')), 80), ''), nama), status = v_st,
         data = d || jsonb_build_object('x', x) where id = r.id;
  return awd_mitra_profil();
end $$;

create or replace function awd_mitra_produk() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(p.data order by p.urut desc), '[]'::jsonb) from produk p where p.merchant_id = awd_mitra_id() $$;

create or replace function awd_mitra_produk_simpan(a jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare mid text := awd_mitra_id(); pid text := nullif(a->>'id',''); d jsonb;
begin
  if mid is null then raise exception 'Toko belum terdaftar'; end if;
  d := jsonb_strip_nulls(jsonb_build_object(
    'n', left(coalesce(a->>'n',''), 80), 'k', left(coalesce(a->>'k',''), 60), 'kd', upper(left(coalesce(a->>'kd',''), 20)),
    'd', left(coalesce(a->>'d',''), 300), 'img', a->>'img',
    'h', coalesce(awd_int(a->>'h'), 0), 'st', coalesce(awd_int(a->>'st'), 0), 'st0', coalesce(awd_int(a->>'st0'), 0),
    'on', case when a->>'on' in ('0','false') then 0 else 1 end, 'hb', case when a->>'hb' in ('1','true') then 1 else 0 end,
    'dc', case when a->>'dc' in ('1','true') then 1 else 0 end,
    'dt', case when a->>'dt' = 'Rp' then 'Rp' when a->>'dc' in ('1','true') then '%' else '' end,
    'dv', case when coalesce(a->>'dv','') ~ '^[0-9]+(\.[0-9]+)?$' then (a->>'dv')::numeric else 0 end,
    'dm', coalesce(awd_int(a->>'dm'), 0)));
  if coalesce(d->>'n','') = '' or coalesce((d->>'h')::int, 0) <= 0 then raise exception 'Nama dan harga produk wajib diisi'; end if;
  if pid is null then
    pid := 'P' || (extract(epoch from clock_timestamp()) * 1000)::bigint;
    insert into produk (id, merchant_id, data) values (pid, mid, d || jsonb_build_object('id', pid));
  else
    if not exists (select 1 from produk where id = pid and merchant_id = mid) then raise exception 'Produk tidak ditemukan'; end if;
    update produk set data = data || d || jsonb_build_object('id', pid) where id = pid;
  end if;
  return d || jsonb_build_object('id', pid);
end $$;

create or replace function awd_mitra_produk_hapus(a jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
begin
  delete from produk where id = a->>'id' and merchant_id = awd_mitra_id();
  return to_jsonb(1);
end $$;

create or replace function awd_mitra_pesanan() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(awd_mitra_ord(x.data) order by x.urut desc), '[]'::jsonb)
  from (select data, urut from pesanan where awd_mitra_milik(data) order by urut desc limit 100) x $$;

create or replace function awd_mitra_pesanan_status(a jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare o pesanan%rowtype; st text := a->>'s'; it jsonb;
begin
  if merchant_saya() is null then raise exception 'Toko belum aktif'; end if;
  select * into o from pesanan where id = a->>'id' and awd_mitra_milik(data) for update;
  if not found then raise exception 'Pesanan tidak ditemukan'; end if;
  if st = 'Diproses' and o.status = 'Baru' then
    update pesanan set status = 'Diproses', data = data || jsonb_build_object('s', 'Diproses') where id = o.id;
  elsif st = 'Batal' and o.status in ('Baru','Diproses') then
    update pesanan set status = 'Dibatalkan', data = data || jsonb_build_object('s', 'Dibatalkan') where id = o.id;
    for it in select * from jsonb_array_elements(coalesce(o.data->'items', '[]'::jsonb)) loop   -- kembalikan stok
      update produk set data = jsonb_set(data, '{st}', to_jsonb(coalesce(awd_int(data->>'st'), 0) + greatest(1, coalesce(awd_int(it->>'q'), 1))))
       where id = it->>'id' and merchant_id = awd_mitra_id();
    end loop;
  elsif st = 'Siap' and o.status = 'Diproses' then
    update pesanan set data = data || jsonb_build_object('siap', 1) where id = o.id;
  else raise exception 'Status pesanan tidak bisa diubah'; end if;
  return to_jsonb(1);
end $$;

create or replace function awd_mitra_lacak(a jsonb) returns jsonb language plpgsql security definer stable set search_path = public as $$
declare o pesanan%rowtype; dv pengguna%rowtype; tk jsonb; tj jsonb; dr jsonb; target jsonb; fase text; km double precision; sisa int;
begin
  select * into o from pesanan where id = a->>'id' and awd_mitra_milik(data);
  if not found or coalesce(o.data->>'d','') = '' then return jsonb_build_object('fase', 'cari'); end if;
  fase := case when o.data->>'s' = 'Diantar' then 'antar' else 'pickup' end;
  tk := (select awd_ll(p.data->'x'->>'gps') from pengguna p where p.id = awd_mitra_id());
  tj := case when jsonb_typeof(o.data->'adr') = 'object' and (o.data->'adr'->>'lat') ~ '^-?[0-9.]+$' and (o.data->'adr'->>'lng') ~ '^-?[0-9.]+$'
             then jsonb_build_object('lat', (o.data->'adr'->>'lat')::numeric, 'lng', (o.data->'adr'->>'lng')::numeric) end;
  select * into dv from pengguna where tipe = 'driver' and nama = o.data->>'d' limit 1;
  dr := awd_ll(dv.data->'x'->>'gps');
  target := case when fase = 'antar' then tj else tk end;
  if dr is not null and target is not null then
    km := 2 * 6371 * asin(sqrt(power(sin(radians(((target->>'lat')::double precision - (dr->>'lat')::double precision) / 2)), 2)
          + cos(radians((dr->>'lat')::double precision)) * cos(radians((target->>'lat')::double precision))
          * power(sin(radians(((target->>'lng')::double precision - (dr->>'lng')::double precision) / 2)), 2)));
    sisa := greatest(1, round(km / 20 * 60));
  end if;
  return jsonb_build_object('fase', fase, 'toko', tk, 'tujuan', tj,
    'driver', jsonb_build_object('nama', o.data->>'d', 'hp', dv.data->>'hp', 'plat', dv.data->>'plate', 'kendaraan', dv.data->>'sub', 'foto_path', dv.data->'x'->>'foto_path',
              'lat', dr->'lat', 'lng', dr->'lng', 'sisa', sisa));
end $$;

create or replace function awd_mitra_statistik() returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('selesai', count(*) filter (where status = 'Selesai'), 'masuk', count(*),
    'gagal', count(*) filter (where status = 'Dibatalkan'),
    'penghasilan', coalesce(sum(coalesce(awd_int(data->>'sub'), total)) filter (where status = 'Selesai'), 0))
  from pesanan where awd_mitra_milik(data) $$;

create or replace function awd_mitra_saldo() returns jsonb language plpgsql security definer stable set search_path = public as $$
declare mid text := awd_mitra_id(); masuk bigint; keluar bigint; rw jsonb;
begin
  select coalesce(sum(coalesce(awd_int(data->>'sub'), total)), 0) into masuk from pesanan where status = 'Selesai' and awd_mitra_milik(data);
  select coalesce(sum(jumlah), 0) into keluar from pencairan where merchant_id = mid and status in ('Menunggu','Disetujui');
  select coalesce(jsonb_agg(jsonb_build_object('t', u.t, 'v', u.v) order by u.w desc), '[]'::jsonb) into rw from (
    select * from (
      select 'Pesanan ' || id as t, coalesce(awd_int(data->>'sub'), total) as v, diubah_pada as w from pesanan where status = 'Selesai' and awd_mitra_milik(data)
      union all
      select 'Pencairan ke ' || coalesce(bank,'-') || ' (' || lower(status) || ')', -jumlah, dibuat_pada from pencairan where merchant_id = mid and status <> 'Ditolak'
    ) z order by w desc limit 30) u;
  return jsonb_build_object('saldo', masuk - keluar, 'riwayat', rw);
end $$;

create or replace function awd_mitra_cair(a jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare j int := awd_int(a->>'jumlah'); sd bigint;
begin
  if merchant_saya() is null then raise exception 'Toko belum aktif'; end if;
  if j is null or j < 50000 then raise exception 'Minimal pencairan Rp50.000'; end if;
  sd := (awd_mitra_saldo()->>'saldo')::bigint;
  if j > sd then raise exception 'Saldo tidak cukup'; end if;
  if coalesce(trim(a->>'bank'),'') = '' or coalesce(trim(a->>'no'),'') = '' then raise exception 'Lengkapi data rekening'; end if;
  insert into pencairan (merchant_id, jumlah, bank, no_rek, atas_nama)
  values (awd_mitra_id(), j, left(a->>'bank', 40), left(a->>'no', 40), left(coalesce(a->>'nama',''), 80));
  return to_jsonb(1);
end $$;

revoke all on function awd_mitra_id(), awd_mitra_milik(jsonb), awd_mitra_profil(), awd_mitra_daftar(jsonb), awd_mitra_simpan_toko(jsonb),
  awd_mitra_produk(), awd_mitra_produk_simpan(jsonb), awd_mitra_produk_hapus(jsonb), awd_mitra_pesanan(), awd_mitra_pesanan_status(jsonb),
  awd_mitra_lacak(jsonb), awd_mitra_statistik(), awd_mitra_saldo(), awd_mitra_cair(jsonb) from public, anon;
grant execute on function awd_mitra_id(), awd_mitra_milik(jsonb), awd_mitra_profil(), awd_mitra_daftar(jsonb), awd_mitra_simpan_toko(jsonb),
  awd_mitra_produk(), awd_mitra_produk_simpan(jsonb), awd_mitra_produk_hapus(jsonb), awd_mitra_pesanan(), awd_mitra_pesanan_status(jsonb),
  awd_mitra_lacak(jsonb), awd_mitra_statistik(), awd_mitra_saldo(), awd_mitra_cair(jsonb) to authenticated;

-- Foto produk / logo toko: bucket publik "produk", unggah hanya oleh akun yang sudah masuk
do $$
begin
  insert into storage.buckets (id, name, public) values ('produk', 'produk', true) on conflict (id) do nothing;
  drop policy if exists "awd toko unggah foto" on storage.objects;
  create policy "awd toko unggah foto" on storage.objects for insert to authenticated with check (bucket_id = 'produk');
exception when others then
  raise notice 'Bucket penyimpanan dilewati: %', sqlerrm;
end $$;

-- =====================================================================
-- BAGIAN F. AWD Driver (aplikasi Android native Kotlin)
-- Aplikasi membaca view drv_driver, drv_profil, drv_pesanan, drv_pengaturan dan tabel chat_driver,
-- serta memanggil fungsi set_online, terima_pesanan, ubah_status_pesanan, perbarui_lokasi, simpan_biodata.
-- Data driver disimpan di tabel pengguna (tipe 'driver') mengikuti bentuk panel; lokasi driver = x.gps
-- (dibaca juga oleh pelacakan di aplikasi Pelanggan dan Toko).
-- Alur pesanan: toko menerima (Diproses) -> muncul sebagai tawaran "Baru" bagi driver online ->
-- driver terima (data.d + data.did terisi) -> Diantar -> Selesai.
-- =====================================================================
create or replace function drv_id() returns text language sql stable security definer set search_path = public as $$
  select id from pengguna where auth_id = auth.uid() and tipe = 'driver' limit 1 $$;

create or replace view drv_profil as
select p.auth_id::text as id, p.nama, p.data->>'hp' as telepon
from pengguna p where p.tipe = 'driver' and p.auth_id = auth.uid();

create or replace view drv_driver as
select p.auth_id::text as user_id, p.data->>'sub' as kendaraan, p.data->>'plate' as plat,
       p.data->'x'->>'ktp' as nik, p.data->>'adr' as alamat, p.data->'x'->>'foto_path' as foto_diri,
       p.status as status,
       coalesce((p.data->'x'->>'online') in ('true','1'), false) as online,
       (case when p.data->>'r' ~ '^[0-9]+(\.[0-9]+)?$' then (p.data->>'r')::numeric else 5.0 end)::float8 as rating
from pengguna p where p.tipe = 'driver' and p.auth_id = auth.uid();

-- Pesanan untuk driver yang sedang login: tawaran (toko sudah menerima, belum ada driver, driver aktif & online)
-- dan pesanan miliknya. Status "Diproses" tanpa driver ditampilkan sebagai "Baru" (tawaran).
create or replace view drv_pesanan as
select p.urut as id, p.id as kode,
       p.data->>'c' as pelanggan_nama, p.data->>'m' as merchant_nama,
       coalesce(nullif(mm.data->>'adr',''), p.data->>'m') as alamat_ambil,
       case when jsonb_typeof(p.data->'adr') = 'object'
              then coalesce(nullif(concat_ws(', ', nullif(p.data->'adr'->>'street',''), nullif(p.data->'adr'->>'desa',''), nullif(p.data->'adr'->>'kec','')), ''), p.data->'adr'->>'alamat', p.data->'adr'->>'label')
            when jsonb_typeof(p.data->'adr') = 'string' then p.data->>'adr' end as alamat_antar,
       p.data->>'note' as catatan,
       case when (p.data->>'did' = me.id or (coalesce(p.data->>'did','') = '' and coalesce(p.data->>'d','') = me.nama))
            then me.auth_id::text end as driver_id,
       case when p.status in ('Selesai','Dibatalkan','Diantar') then p.status
            when p.status = 'Diproses' and coalesce(p.data->>'d','') = '' and coalesce(p.data->>'did','') = '' then 'Baru'
            else 'Diproses' end as status,
       coalesce(awd_int(p.data->>'fee'), 0)::bigint as ongkir,
       round(coalesce(awd_int(p.data->>'fee'), 0) * ks.kom / 100.0)::bigint as komisi,
       coalesce(p.total, 0)::bigint as total,
       p.data->>'pay' as metode_bayar,
       (awd_ll(mm.data->'x'->>'gps')->>'lat')::float8 as ambil_lat,
       (awd_ll(mm.data->'x'->>'gps')->>'lng')::float8 as ambil_lng,
       case when jsonb_typeof(p.data->'adr') = 'object' and (p.data->'adr'->>'lat') ~ '^-?[0-9.]+$' then (p.data->'adr'->>'lat')::float8 end as antar_lat,
       case when jsonb_typeof(p.data->'adr') = 'object' and (p.data->'adr'->>'lng') ~ '^-?[0-9.]+$' then (p.data->'adr'->>'lng')::float8 end as antar_lng,
       p.diubah_pada as dibuat_pada
from pesanan p
join lateral (select d.id, d.nama, d.auth_id, d.status,
                     coalesce((d.data->'x'->>'online') in ('true','1'), false) as online
                from pengguna d where d.tipe = 'driver' and d.auth_id = auth.uid() limit 1) me on true
left join lateral (select m.data from pengguna m where m.tipe = 'merchant'
                    and (m.id = p.data->>'mid' or m.nama = p.data->>'m') limit 1) mm on true
cross join lateral (select coalesce((select case when g.data->>'kom' ~ '^[0-9]+(\.[0-9]+)?$' then (g.data->>'kom')::numeric end
                                       from pengaturan g where g.kunci = 'sistem'), 0) as kom) ks
where (p.status = 'Diproses' and coalesce(p.data->>'d','') = '' and coalesce(p.data->>'did','') = '' and me.status = 'Aktif' and me.online)
   or (p.data->>'did' = me.id)
   or (coalesce(p.data->>'did','') = '' and coalesce(p.data->>'d','') <> '' and p.data->>'d' = me.nama);

-- Pengaturan dari panel yang dibaca aplikasi (layanan, tampilan, tarif, ketentuan, sistem, spanduk)
create or replace view drv_pengaturan as
select g.kunci::text as kunci, g.data from pengaturan g where g.kunci in ('layanan','tampilan_driver','tarif','ketentuan_driver')
union all
select 'sistem'::text, jsonb_build_object('kom', g.data->'kom', 'jam', g.data->'jam', 'reg_d', g.data->'reg_d', 'mt', g.data->'mt')
  from pengaturan g where g.kunci = 'sistem'
union all
select 'spanduk'::text, jsonb_build_object('items', coalesce(
         (select jsonb_agg(s.data || jsonb_build_object('app', coalesce(s.data->>'app','Pelanggan')) order by s.id) from spanduk s), '[]'::jsonb));

revoke all on drv_profil, drv_driver, drv_pesanan, drv_pengaturan from public, anon;
grant select on drv_profil, drv_driver, drv_pesanan to authenticated;
grant select on drv_pengaturan to anon, authenticated;

-- Chat driver <-> admin
create table if not exists chat_driver (
  id bigint generated always as identity primary key,
  driver_id uuid not null,
  pengirim text not null check (pengirim in ('driver','admin')),
  isi text not null check (length(isi) between 1 and 500),
  dibuat_pada timestamptz not null default now());
create index if not exists chat_driver_idx on chat_driver (driver_id, id);
alter table chat_driver enable row level security;
drop policy if exists chat_driver_baca on chat_driver;
create policy chat_driver_baca on chat_driver for select to authenticated using (driver_id = auth.uid() or public.peran_admin() is not null);
drop policy if exists chat_driver_kirim on chat_driver;
create policy chat_driver_kirim on chat_driver for insert to authenticated
  with check ((driver_id = auth.uid() and pengirim = 'driver' and drv_id() is not null)
           or (public.peran_admin() is not null and pengirim = 'admin'));
do $$ begin alter publication supabase_realtime add table public.chat_driver;
exception when duplicate_object then null; end $$;

-- Fungsi yang dipanggil aplikasi
create or replace function set_online(p_online boolean) returns void language plpgsql security definer set search_path = public as $$
declare r pengguna%rowtype;
begin
  select * into r from pengguna where auth_id = auth.uid() and tipe = 'driver' for update;
  if not found then raise exception 'Lengkapi biodata terlebih dahulu'; end if;
  if p_online and r.status <> 'Aktif' then raise exception 'Akun driver belum aktif / belum diverifikasi admin'; end if;
  update pengguna set data = jsonb_set(data, '{x}', coalesce(data->'x', '{}'::jsonb)
         || jsonb_build_object('online', p_online, 'online_at', to_char(now() at time zone 'Asia/Jakarta', 'HH24.MI'))) where id = r.id;
end $$;

create or replace function terima_pesanan(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
declare r pengguna%rowtype; o pesanan%rowtype;
begin
  select * into r from pengguna where auth_id = auth.uid() and tipe = 'driver';
  if not found or r.status <> 'Aktif' or not coalesce((r.data->'x'->>'online') in ('true','1'), false) then
    raise exception 'Anda harus aktif dan online untuk menerima pesanan'; end if;
  select * into o from pesanan where urut = p_id and status = 'Diproses'
     and coalesce(data->>'d','') = '' and coalesce(data->>'did','') = '' for update;
  if not found then raise exception 'Pesanan sudah diambil driver lain'; end if;
  update pesanan set data = data || jsonb_build_object('d', r.nama, 'did', r.id) where urut = p_id;
end $$;

create or replace function ubah_status_pesanan(p_id bigint, p_status text) returns void language plpgsql security definer set search_path = public as $$
declare r pengguna%rowtype; o pesanan%rowtype;
begin
  select * into r from pengguna where auth_id = auth.uid() and tipe = 'driver';
  if not found then raise exception 'Akun driver tidak ditemukan'; end if;
  select * into o from pesanan where urut = p_id
     and (data->>'did' = r.id or (coalesce(data->>'did','') = '' and coalesce(data->>'d','') <> '' and data->>'d' = r.nama)) for update;
  if not found then raise exception 'Pesanan tidak ditemukan'; end if;
  if o.status = 'Diproses' and p_status = 'Diantar' then
    update pesanan set status = 'Diantar', data = data || jsonb_build_object('s', 'Diantar', 'did', r.id) where urut = p_id;
  elsif o.status = 'Diantar' and p_status = 'Selesai' then
    update pesanan set status = 'Selesai', data = data || jsonb_build_object('s', 'Selesai', 'did', r.id) where urut = p_id;
    update pengguna set data = jsonb_set(data, '{n}', to_jsonb(coalesce(awd_int(data->>'n'), 0) + 1)) where id = r.id;
  else
    raise exception 'Perubahan status % ke % tidak diizinkan', o.status, p_status;
  end if;
end $$;

create or replace function perbarui_lokasi(p_lat double precision, p_lng double precision) returns void language plpgsql security definer set search_path = public as $$
begin
  if p_lat is null or p_lng is null or abs(p_lat) > 90 or abs(p_lng) > 180 then raise exception 'Koordinat tidak valid'; end if;
  update pengguna set data = jsonb_set(data, '{x}', coalesce(data->'x', '{}'::jsonb)
         || jsonb_build_object('gps', round(p_lat::numeric, 6)::text || ', ' || round(p_lng::numeric, 6)::text,
                               'gps_at', to_char(now() at time zone 'Asia/Jakarta', 'HH24.MI.SS')))
   where auth_id = auth.uid() and tipe = 'driver';
end $$;

create or replace function simpan_biodata(p_nama text, p_nik text, p_telepon text, p_alamat text,
  p_kendaraan text, p_plat text, p_foto text) returns void language plpgsql security definer set search_path = public as $$
declare r pengguna%rowtype; v_id text; v_email text;
begin
  if auth.uid() is null then raise exception 'Belum login'; end if;
  if coalesce(trim(p_nama),'') = '' or coalesce(trim(p_telepon),'') = '' or coalesce(trim(p_alamat),'') = ''
     or coalesce(trim(p_kendaraan),'') = '' or coalesce(trim(p_plat),'') = '' then
    raise exception 'Semua biodata wajib diisi'; end if;
  if coalesce(p_nik,'') !~ '^[0-9]{16}$' then raise exception 'NIK harus 16 digit angka'; end if;
  if coalesce(p_foto,'') = '' then raise exception 'Foto wajah wajib diunggah'; end if;
  if p_foto not like auth.uid()::text || '/%' then raise exception 'Foto tidak valid'; end if;
  select * into r from pengguna where auth_id = auth.uid() for update;
  if found and r.tipe <> 'driver' then raise exception 'Akun ini bukan akun driver'; end if;
  if not found then
    if coalesce((select data->>'reg_d' from pengaturan where kunci = 'sistem'), '1') in ('0','false') then
      raise exception 'Pendaftaran driver baru sedang ditutup'; end if;
    select email into v_email from auth.users where id = auth.uid();
    if v_email like '%@driver.awd.app' then v_email := ''; end if;   -- login lewat nomor HP: email buatan tidak ditampilkan
    select 'D' || (coalesce(max(nullif(regexp_replace(id, '\D', '', 'g'), '')::bigint), 0) + 1) into v_id from pengguna;
    insert into pengguna (id, tipe, nama, status, data, auth_id) values (v_id, 'driver', left(trim(p_nama), 80), 'Menunggu verifikasi',
      jsonb_build_object('id', v_id, 't', 'driver', 'name', left(trim(p_nama), 80), 'sub', left(trim(p_kendaraan), 60), 'area', '',
        'n', 0, 'r', '5.0', 's', 'Menunggu verifikasi', 'adr', left(trim(p_alamat), 200), 'hp', left(trim(p_telepon), 20),
        'plate', upper(left(trim(p_plat), 15)), 'jn', to_char(now(), 'Mon YYYY'),
        'x', jsonb_build_object('email', coalesce(v_email,''), 'login', 'Kata sandi', 'gps', '', 'online', false,
             'ktp', p_nik, 'foto_path', p_foto, 'photo', '', 'ktpf', '', 'sim', '', 'simf', '', 'stnkf', '', 'vph', '',
             'bank', '', 'rek', '', 'an', '')),
      auth.uid());
  else
    update pengguna set nama = left(trim(p_nama), 80),
      data = data || jsonb_build_object('name', left(trim(p_nama), 80), 'sub', left(trim(p_kendaraan), 60),
               'adr', left(trim(p_alamat), 200), 'hp', left(trim(p_telepon), 20), 'plate', upper(left(trim(p_plat), 15)),
               'x', coalesce(data->'x', '{}'::jsonb) || jsonb_build_object('ktp', p_nik, 'foto_path', p_foto))
     where id = r.id;
  end if;
end $$;

revoke all on function drv_id(), set_online(boolean), terima_pesanan(bigint), ubah_status_pesanan(bigint,text),
  perbarui_lokasi(double precision,double precision),
  simpan_biodata(text,text,text,text,text,text,text) from public, anon;
grant execute on function drv_id(), set_online(boolean), terima_pesanan(bigint), ubah_status_pesanan(bigint,text),
  perbarui_lokasi(double precision,double precision),
  simpan_biodata(text,text,text,text,text,text,text) to authenticated;

-- Foto wajah driver: bucket privat "foto-driver"; driver hanya mengakses folder miliknya, admin boleh melihat semua
do $$
begin
  insert into storage.buckets (id, name, public) values ('foto-driver', 'foto-driver', false) on conflict (id) do nothing;
  drop policy if exists "driver unggah foto" on storage.objects;
  create policy "driver unggah foto" on storage.objects for insert to authenticated
    with check (bucket_id = 'foto-driver' and (storage.foldername(name))[1] = auth.uid()::text);
  drop policy if exists "driver lihat foto" on storage.objects;
  create policy "driver lihat foto" on storage.objects for select to authenticated
    using (bucket_id = 'foto-driver' and ((storage.foldername(name))[1] = auth.uid()::text or public.peran_admin() is not null));
exception when others then
  raise notice 'Bucket foto-driver dilewati: %', sqlerrm;
end $$;

-- =====================================================================
-- BAGIAN G. Saldo, topup, dan pencairan untuk Pelanggan, Toko, dan Driver
-- Semua saldo = jumlah buku besar dompet_mutasi. Pemasukan: topup admin, pendapatan pesanan selesai.
-- Pencairan: saldo langsung berkurang saat diajukan; bila ditolak admin, saldo dikembalikan otomatis.
-- =====================================================================
create table if not exists dompet_mutasi (
  id bigint generated always as identity primary key,
  pemilik_tipe text not null check (pemilik_tipe in ('customer','merchant','driver')),
  pemilik_id text not null,
  jumlah bigint not null check (jumlah <> 0),
  jenis text not null check (jenis in ('topup','pendapatan','pencairan','batal_cair','koreksi')),
  ket text,
  ref text,
  dibuat_pada timestamptz not null default now());
create unique index if not exists dompet_mutasi_ref_u on dompet_mutasi (jenis, ref, pemilik_id) where ref is not null;
create index if not exists dompet_mutasi_p on dompet_mutasi (pemilik_tipe, pemilik_id, id);
alter table dompet_mutasi enable row level security;
drop policy if exists dompet_admin_baca on dompet_mutasi;
create policy dompet_admin_baca on dompet_mutasi for select to authenticated using (public.peran_admin() is not null);
-- Menulis hanya lewat fungsi (tidak ada kebijakan insert/update langsung).

alter table pencairan add column if not exists pemilik_tipe text not null default 'merchant';
alter table pencairan add column if not exists biaya integer not null default 0;
alter table pencairan add column if not exists catatan text;
alter table pencairan add column if not exists diproses_pada timestamptz;
alter table pencairan add column if not exists diproses_oleh text;
create index if not exists pencairan_tipe_idx on pencairan (pemilik_tipe, id);

create or replace function dompet_saldo(p_tipe text, p_id text) returns bigint language sql stable security definer set search_path = public as $$
  select coalesce(sum(jumlah), 0)::bigint from dompet_mutasi where pemilik_tipe = p_tipe and pemilik_id = p_id $$;

create or replace function awd_ketentuan() returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'min',   coalesce((select awd_int(g.data->>'min_cair')   from pengaturan g where g.kunci = 'ketentuan_driver'), 50000),
    'biaya', coalesce((select awd_int(g.data->>'biaya_cair') from pengaturan g where g.kunci = 'ketentuan_driver'), 0)) $$;

-- Pemilik akun yang sedang login (pelanggan terhubung lewat auth_id atau x.uid)
create or replace function awd_pemilik() returns pengguna language sql stable security definer set search_path = public as $$
  select p from pengguna p
   where p.auth_id = auth.uid() or (p.tipe = 'customer' and p.data->'x'->>'uid' = auth.uid()::text)
   order by p.id limit 1 $$;

create or replace function awd_saldo() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare o pengguna; k jsonb := awd_ketentuan();
begin
  o := awd_pemilik();
  if o.id is null then
    return jsonb_build_object('saldo', 0, 'riwayat', '[]'::jsonb, 'pencairan', '[]'::jsonb, 'min', (k->>'min')::int, 'biaya', (k->>'biaya')::int);
  end if;
  return jsonb_build_object('saldo', dompet_saldo(o.tipe, o.id),
    'riwayat', coalesce((select jsonb_agg(jsonb_build_object('t', coalesce(m.ket, m.jenis), 'v', m.jumlah, 'j', m.jenis,
                 'at', to_char(m.dibuat_pada at time zone 'Asia/Jakarta', 'DD Mon HH24:MI')) order by m.id desc)
               from (select * from dompet_mutasi where pemilik_tipe = o.tipe and pemilik_id = o.id order by id desc limit 30) m), '[]'::jsonb),
    'pencairan', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'jumlah', c.jumlah, 'bank', c.bank, 'status', c.status,
                 'catatan', c.catatan, 'at', to_char(c.dibuat_pada at time zone 'Asia/Jakarta', 'DD Mon HH24:MI')) order by c.id desc)
               from (select * from pencairan where pemilik_tipe = o.tipe and merchant_id = o.id order by id desc limit 20) c), '[]'::jsonb),
    'min', (k->>'min')::int, 'biaya', (k->>'biaya')::int);
end $$;

create or replace function awd_cair(a jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare o pengguna; k jsonb := awd_ketentuan(); j int := awd_int(a->>'jumlah'); sd bigint; pid bigint;
begin
  o := awd_pemilik();
  if o.id is null then raise exception 'Akun tidak ditemukan'; end if;
  if o.tipe = 'merchant' and o.status not in ('Buka','Tutup') then raise exception 'Toko belum aktif'; end if;
  if o.tipe = 'driver' and o.status <> 'Aktif' then raise exception 'Akun driver belum aktif'; end if;
  if o.tipe = 'customer' and lower(o.status) <> 'aktif' then raise exception 'Akun belum aktif'; end if;
  if j is null or j < (k->>'min')::int then raise exception 'Minimal pencairan Rp%', to_char((k->>'min')::int, 'FM999G999G999'); end if;
  if coalesce(trim(a->>'bank'),'') = '' or coalesce(trim(a->>'no'),'') = '' then raise exception 'Lengkapi data rekening'; end if;
  perform pg_advisory_xact_lock(hashtext(o.id));
  sd := dompet_saldo(o.tipe, o.id);
  if j > sd then raise exception 'Saldo tidak cukup'; end if;
  insert into pencairan (merchant_id, pemilik_tipe, jumlah, biaya, bank, no_rek, atas_nama)
  values (o.id, o.tipe, j, (k->>'biaya')::int, left(a->>'bank', 40), left(a->>'no', 40), left(coalesce(a->>'nama',''), 80)) returning id into pid;
  insert into dompet_mutasi (pemilik_tipe, pemilik_id, jumlah, jenis, ket, ref)
  values (o.tipe, o.id, -j, 'pencairan', 'Pencairan ke ' || left(a->>'bank', 40), pid::text);
  return to_jsonb(pid);
end $$;

-- Aplikasi Toko memakai nama lama; sekarang membaca buku besar yang sama
create or replace function awd_mitra_saldo() returns jsonb language sql stable security definer set search_path = public as $$ select awd_saldo() $$;
create or replace function awd_mitra_cair(a jsonb) returns jsonb language sql security definer set search_path = public as $$ select awd_cair(a) $$;

-- Fungsi admin (panel): topup, proses pencairan, lihat saldo
create or replace function admin_topup(p_tipe text, p_id text, p_jumlah bigint, p_ket text) returns void language plpgsql security definer set search_path = public as $$
begin
  if coalesce(public.peran_admin(), '') not in ('Admin Utama','Operator') then raise exception 'Tidak berwenang'; end if;
  if p_jumlah is null or p_jumlah <= 0 or p_jumlah > 100000000 then raise exception 'Jumlah topup tidak valid'; end if;
  if not exists (select 1 from pengguna where id = p_id and tipe = p_tipe) then raise exception 'Pengguna tidak ditemukan'; end if;
  insert into dompet_mutasi (pemilik_tipe, pemilik_id, jumlah, jenis, ket)
  values (p_tipe, p_id, p_jumlah, 'topup', coalesce(nullif(left(trim(coalesce(p_ket,'')), 80), ''), 'Topup saldo oleh admin'));
  insert into log_audit (admin_id, peran, jam, aksi) values (auth.uid(), public.peran_admin(),
    to_char(now() at time zone 'Asia/Jakarta', 'HH24:MI'), 'Topup saldo ' || p_id || ' Rp' || p_jumlah);
end $$;

create or replace function admin_proses_cair(p_id bigint, p_setuju boolean, p_catatan text) returns void language plpgsql security definer set search_path = public as $$
declare c pencairan%rowtype;
begin
  if coalesce(public.peran_admin(), '') not in ('Admin Utama','Operator') then raise exception 'Tidak berwenang'; end if;
  select * into c from pencairan where id = p_id for update;
  if not found then raise exception 'Pengajuan tidak ditemukan'; end if;
  if c.status <> 'Menunggu' then raise exception 'Pengajuan sudah diproses'; end if;
  update pencairan set status = case when p_setuju then 'Disetujui' else 'Ditolak' end,
         catatan = left(coalesce(p_catatan,''), 120), diproses_pada = now(), diproses_oleh = public.peran_admin() where id = p_id;
  if not p_setuju then
    insert into dompet_mutasi (pemilik_tipe, pemilik_id, jumlah, jenis, ket, ref)
    values (c.pemilik_tipe, c.merchant_id, c.jumlah, 'batal_cair', 'Pencairan ditolak (dikembalikan)', p_id::text) on conflict do nothing;
  end if;
  insert into log_audit (admin_id, peran, jam, aksi) values (auth.uid(), public.peran_admin(),
    to_char(now() at time zone 'Asia/Jakarta', 'HH24:MI'), (case when p_setuju then 'Menyetujui' else 'Menolak' end) || ' pencairan #' || p_id);
end $$;

create or replace function admin_saldo(p_tipe text, p_id text) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if public.peran_admin() is null then raise exception 'Tidak berwenang'; end if;
  return jsonb_build_object('saldo', dompet_saldo(p_tipe, p_id),
    'riwayat', coalesce((select jsonb_agg(jsonb_build_object('t', coalesce(m.ket, m.jenis), 'v', m.jumlah, 'j', m.jenis,
                 'at', to_char(m.dibuat_pada at time zone 'Asia/Jakarta', 'DD Mon HH24:MI')) order by m.id desc)
               from (select * from dompet_mutasi where pemilik_tipe = p_tipe and pemilik_id = p_id order by id desc limit 30) m), '[]'::jsonb));
end $$;

-- Pendapatan otomatis saat pesanan Selesai: toko menerima subtotal; driver menerima ongkir dikurangi komisi platform
create or replace function kredit_pesanan() returns trigger language plpgsql security definer set search_path = public as $$
declare v_mid text; v_did text; v_sub bigint; v_fee bigint; v_kom numeric; v_kd bigint;
begin
  if new.status = 'Selesai' and old.status is distinct from 'Selesai' then
    v_mid := coalesce(nullif(new.data->>'mid',''), (select id from pengguna where tipe = 'merchant' and nama = new.data->>'m' limit 1));
    v_did := coalesce(nullif(new.data->>'did',''),
                      (select id from pengguna where tipe = 'driver' and coalesce(new.data->>'d','') <> '' and nama = new.data->>'d' limit 1));
    v_sub := coalesce(awd_int(new.data->>'sub'), new.total, 0);
    v_fee := coalesce(awd_int(new.data->>'fee'), 0);
    v_kom := coalesce((select case when g.data->>'kom' ~ '^[0-9]+(\.[0-9]+)?$' then (g.data->>'kom')::numeric end
                         from pengaturan g where g.kunci = 'sistem'), 0);
    if v_mid is not null and v_sub > 0 then
      insert into dompet_mutasi (pemilik_tipe, pemilik_id, jumlah, jenis, ket, ref)
      values ('merchant', v_mid, v_sub, 'pendapatan', 'Pesanan ' || new.id, new.id) on conflict do nothing;
    end if;
    v_kd := v_fee - round(v_fee * v_kom / 100.0);
    if v_did is not null and v_kd > 0 then
      insert into dompet_mutasi (pemilik_tipe, pemilik_id, jumlah, jenis, ket, ref)
      values ('driver', v_did, v_kd, 'pendapatan', 'Ongkir pesanan ' || new.id, new.id) on conflict do nothing;
    end if;
  end if;
  return new;
end $$;
drop trigger if exists pesanan_kredit on pesanan;
create trigger pesanan_kredit after update of status on pesanan for each row execute function kredit_pesanan();

revoke all on function dompet_saldo(text,text), awd_ketentuan(), awd_pemilik(), awd_saldo(), awd_cair(jsonb),
  admin_topup(text,text,bigint,text), admin_proses_cair(bigint,boolean,text), admin_saldo(text,text) from public, anon;
grant execute on function dompet_saldo(text,text), awd_ketentuan(), awd_pemilik(), awd_saldo(), awd_cair(jsonb),
  admin_topup(text,text,bigint,text), admin_proses_cair(bigint,boolean,text), admin_saldo(text,text) to authenticated;
revoke all on function awd_mitra_saldo(), awd_mitra_cair(jsonb) from public, anon;
grant execute on function awd_mitra_saldo(), awd_mitra_cair(jsonb) to authenticated;

-- Konfigurasi baru dari panel: logo, bantuan, wilayah (dibaca aplikasi tanpa login)
insert into public.pengaturan (kunci, data) values
  ('logo', '{"img": ""}'::jsonb),
  ('bantuan', '{"wa": "", "email": "", "jam": "08.00-21.00", "faq": [{"q": "Bagaimana cara memesan?", "a": "Pilih layanan, pilih toko, masukkan produk ke keranjang, lalu checkout."}, {"q": "Bagaimana memantau pesanan?", "a": "Buka tab Aktivitas untuk melihat status dan posisi driver."}]}'::jsonb),
  ('wilayah', '{"prov": "Jawa Barat", "kab": "Kab. Cirebon", "kec": {"Arjawinangun": ["Arjawinangun", "Jungjang", "Tegalgubug"], "Astanajapura": [], "Babakan": [], "Beber": [], "Ciledug": [], "Ciwaringin": [], "Depok": [], "Dukupuntang": [], "Gebang": [], "Gegesik": [], "Gempol": [], "Greged": [], "Gunungjati": [], "Jamblang": [], "Kaliwedi": [], "Kapetakan": [], "Karangsembung": [], "Karangwareng": [], "Kedawung": [], "Klangenan": [], "Lemahabang": [], "Losari": [], "Mundu": [], "Pabedilan": [], "Pabuaran": [], "Palimanan": [], "Pangenan": [], "Panguragan": [], "Pasaleman": [], "Plered": [], "Plumbon": [], "Sedong": [], "Sumber": [], "Surantaka": [], "Susukan": [], "Susukanlebak": [], "Talun": [], "Tengah Tani": [], "Waled": [], "Weru": []}}'::jsonb)
on conflict (kunci) do nothing;

-- Foto driver tampil di aplikasi Pelanggan/Toko (nama, foto, motor, plat), jadi bucket dibuat publik
do $$ begin update storage.buckets set public = true where id = 'foto-driver';
exception when others then raise notice 'Bucket foto-driver dilewati: %', sqlerrm; end $$;

-- =====================================================================
-- BAGIAN G2. Pendaftaran Toko lengkap (foto wajah, NIK, email, alamat, titik koordinat, foto toko) + ukuran logo bawaan
-- =====================================================================
create or replace function awd_mitra_daftar(a jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare v_id text; v_nama text := left(trim(coalesce(a->>'nama','')), 80); v_pemilik text := left(trim(coalesce(a->>'pemilik','')), 80);
        v_email text; v_gps text;
begin
  if auth.uid() is null then raise exception 'Harus masuk dulu'; end if;
  if awd_mitra_id() is not null then return awd_mitra_profil(); end if;
  if v_nama = '' or v_pemilik = '' then raise exception 'Nama toko dan nama pemilik wajib diisi'; end if;
  if coalesce(a->>'nik','') !~ '^[0-9]{16}$' then raise exception 'NIK harus 16 digit angka'; end if;
  if coalesce(a->>'foto','') = '' then raise exception 'Foto wajah wajib diunggah'; end if;
  if coalesce(a->>'logo','') = '' then raise exception 'Foto toko wajib diunggah'; end if;
  if length(a->>'foto') > 400000 or length(a->>'logo') > 400000 then raise exception 'Ukuran foto terlalu besar'; end if;
  if coalesce(a->>'lat','') !~ '^-?[0-9.]+$' or coalesce(a->>'lng','') !~ '^-?[0-9.]+$' then raise exception 'Titik koordinat toko wajib diisi'; end if;
  v_email := nullif(left(trim(coalesce(a->>'email','')), 80), '');
  v_gps := round((a->>'lat')::numeric, 6)::text || ', ' || round((a->>'lng')::numeric, 6)::text;
  select 'M' || (coalesce(max(nullif(regexp_replace(id, '\D', '', 'g'), '')::bigint), 0) + 1) into v_id from pengguna;
  insert into pengguna (id, tipe, nama, status, data, auth_id) values (v_id, 'merchant', v_nama, 'Ditangguhkan',
    jsonb_build_object('id', v_id, 't', 'merchant', 'name', v_nama, 'sub', v_pemilik, 'area', left(coalesce(a->>'desa',''), 60),
      'n', 0, 'r', '0.0', 's', 'Ditangguhkan', 'adr', left(coalesce(a->>'adr',''), 240), 'hp', left(coalesce(a->>'hp',''), 20),
      'plate', '', 'jn', to_char(now(), 'Mon YYYY'), 'logo', a->>'logo',
      'x', jsonb_build_object('email', coalesce(v_email,''), 'login', 'Kata sandi', 'gps', v_gps, 'ktp', a->>'nik', 'photo', a->>'foto',
        'kat', left(coalesce(a->>'kat',''), 60), 'lay', left(coalesce(a->>'lay',''), 60),
        'prov', left(coalesce(a->>'prov',''), 40), 'kab', left(coalesce(a->>'kab',''), 40),
        'kec', left(coalesce(a->>'kec',''), 40), 'desa', left(coalesce(a->>'desa',''), 60),
        'desc', '', 'fee', '', 'eta', '', 'jam', '08.00-21.00', 'ktpf', '', 'bank', '', 'rek', '', 'an', '')),
    auth.uid());
  return awd_mitra_profil();
end $$;
revoke all on function awd_mitra_daftar(jsonb) from public, anon;
grant execute on function awd_mitra_daftar(jsonb) to authenticated;

-- Logo dan header bawaan lebih besar (hanya bila masih memakai ukuran awal 64)
update pengaturan set data = data || '{"ls": 96, "h": 200}'::jsonb where kunci = 'tampilan_customer' and coalesce(data->>'ls','64') = '64';
update pengaturan set data = data || '{"ls": 80, "h": 170}'::jsonb where kunci in ('tampilan_merchant','tampilan_driver') and coalesce(data->>'ls','64') = '64';

-- Muat ulang cache skema API agar fungsi dan view baru langsung dikenali aplikasi
notify pgrst, 'reload schema';
