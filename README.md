# indrahulu/laravel-base

Base image Laravel production-ready berbasis `php-fpm-bookworm` dengan:

- `nginx`, `php-fpm`, `supervisor`, `composer`
- Extensions: `bcmath`, `curl`, `exif`, `gd`, `imagick`, `intl`, `mysqli`, `opcache`, `pcntl`, `pdo_mysql`, `pdo_pgsql`, `pdo_sqlite`, `pgsql`, `redis`, `sockets`, `zip`
- 4 runtime roles: `web`, `worker`, `scheduler`, `all`
- Self-signed SSL certificate (sudah di-generate di `docker/ssl/`)
- Dukungan multi versi PHP: `8.2`, `8.3`, `8.4`, `8.5`

Image ini dibangun dari [https://github.com/indrahulu/laravel-base](https://github.com/indrahulu/laravel-base). Image final hasil build dan push bisa diakses di https://hub.docker.com/r/indrahulu/laravel-base

## Image Tags

| Tag | Deskripsi | Push Otomatis |
|-----|-----------|:----------:|
| `php8.5` | Latest per versi PHP | ✅ |
| `php8.5-v1.2.3` | Versioned, immutable | ❌ |
| `php8.5-nightly` | Nightly build | ✅ |
| `php8.4` | Latest per versi PHP | ✅ |
| `php8.4-v1.2.3` | Versioned, immutable | ❌ |
| `php8.4-nightly` | Nightly build | ✅ |
| `php8.3` | Latest per versi PHP | ✅ |
| `php8.3-v1.2.3` | Versioned, immutable | ❌ |
| `php8.3-nightly` | Nightly build | ✅ |
| `php8.2` | Latest per versi PHP | ✅ |
| `php8.2-v1.2.3` | Versioned, immutable | ❌ |
| `php8.2-nightly` | Nightly build | ✅ |

Contoh pull:

```bash
docker pull indrahulu/laravel-base:php8.5
docker pull indrahulu/laravel-base:php8.5-v1.0.0
docker pull indrahulu/laravel-base:php8.5-nightly
docker pull indrahulu/laravel-base:php8.4
docker pull indrahulu/laravel-base:php8.4-v1.0.0
docker pull indrahulu/laravel-base:php8.4-nightly
```

## Lifecycle Rilis

Workflow CI menjalankan build dan smoke test untuk PHP 8.2, 8.3, 8.4, dan 8.5 sebelum image dipublikasikan.

Semua versi PHP harus lulus build dan smoke test sebelum publikasi dimulai. Untuk pemicu publikasi, image yang telah diuji disimpan sementara sebagai artifact GitHub Actions dan digunakan kembali tanpa build ulang. Artifact dihapus setelah semua publikasi berhasil; jika proses gagal atau cleanup tidak berjalan, artifact kedaluwarsa setelah satu hari. Jika artifact sudah kedaluwarsa, jalankan ulang workflow dari tahap build dan test. Push ke Docker Hub tetap dapat gagal sebagian setelah publikasi dimulai.

Jalur publikasi ditentukan oleh pemicu berikut:

| Pemicu | Build dan smoke test | Tag yang di-push |
|--------|----------------------|------------------|
| Pull request ke `master` | Ya | Tidak ada |
| Push ke `master` | Ya | Tidak ada |
| `workflow_dispatch` | Ya | `php<versi>` (latest per versi) |
| Jadwal harian | Ya | `php<versi>-nightly` |
| Push tag `v*` | Ya | `php<versi>-v<versi>` (versioned) dan `php<versi>` (latest), lalu cleanup tag lama |

Release dilakukan dengan membuat tag Git seperti `v1.1.0`. Tag Git `v*` hanya digunakan untuk release stabil terbaru, bukan prerelease atau release versi lama, karena setiap tag tersebut juga memperbarui tag image `php<versi>`. Workflow tidak memvalidasi konvensi ini. Tag versioned digunakan untuk deployment yang immutable, sedangkan tag `php<versi>` mengikuti release terbaru. Gunakan tag `-nightly` hanya untuk validasi build harian, bukan deployment produksi. Perubahan README saja tidak memicu build CI karena CI mengabaikan path tersebut. Workflow `Docker Hub Description` tetap berjalan untuk menyinkronkan README ke Docker Hub.

`workflow_dispatch` berguna untuk mem-push ulang tag latest secara manual setelah build dan smoke test lulus, termasuk jika ref yang dipilih adalah Git tag. Pilih ref dengan hati-hati karena image dari ref tersebut akan memperbarui tag latest. Pull request dan push branch hanya memvalidasi perubahan; keduanya tidak mengubah Docker Hub.

## Build

Versi PHP ditentukan secara eksplisit via `--build-arg`. Build tanpa menentukan versi akan gagal.

```bash
docker build --build-arg PHP_VERSION=8.5 -t indrahulu/laravel-base:php8.5 .
docker build --build-arg PHP_VERSION=8.4 -t indrahulu/laravel-base:php8.4 .
docker build --build-arg PHP_VERSION=8.3 -t indrahulu/laravel-base:php8.3 .
docker build --build-arg PHP_VERSION=8.2 -t indrahulu/laravel-base:php8.2 .
```

## Smoke Test

Smoke test menjalankan stack Compose dengan container untuk setiap role dan cabang konfigurasi penting, lalu memverifikasi:

- Container `running` dan `healthy`
- Strict health path untuk role `web` dan `all`
- PHP version sesuai ekspektasi
- Process `queue:work` dan `schedule:work` aktif
- Batas upload PHP dan Nginx
- HTTP dan HTTPS endpoint merespons

Container logs otomatis di-dump saat test selesai (sukses atau gagal).

```bash
IMAGE=indrahulu/laravel-base:php8.5 bash tests/smoke-test.sh
IMAGE=indrahulu/laravel-base:php8.4 bash tests/smoke-test.sh
IMAGE=indrahulu/laravel-base:php8.3 bash tests/smoke-test.sh
IMAGE=indrahulu/laravel-base:php8.2 bash tests/smoke-test.sh
```

Dengan verifikasi PHP version:

```bash
IMAGE=indrahulu/laravel-base:php8.5 EXPECTED_PHP_VERSION=8.5 bash tests/smoke-test.sh
IMAGE=indrahulu/laravel-base:php8.4 EXPECTED_PHP_VERSION=8.4 bash tests/smoke-test.sh
```

| Variable | Default | Deskripsi |
|----------|---------|----------|
| `IMAGE` | *(wajib)* | Image yang akan di-test |
| `EXPECTED_PHP_VERSION` | *(kosong = skip)* | Verifikasi PHP version di container |
| `WEB_HTTP_PORT` | `18080` | Port HTTP untuk role `web` |
| `WEB_HTTPS_PORT` | `18443` | Port HTTPS untuk role `web` |
| `ALL_HTTP_PORT` | `28080` | Port HTTP untuk role `all` |
| `ALL_HTTPS_PORT` | `28443` | Port HTTPS untuk role `all` |

## Usage

### Runtime Roles

Diatur via environment variable `APP_ROLE`:

| Role | Proses yang Berjalan |
|------|---------------------|
| `web` | `php-fpm` + `nginx` |
| `worker` | `php artisan queue:work` |
| `scheduler` | `php artisan schedule:work` |
| `all` | Semua proses via `supervisor` |

Queue role `worker` menjalankan tepat satu proses `queue:work` per container. Untuk meningkatkan throughput, jalankan beberapa replica container `worker`. Role `all` juga menjalankan tepat satu queue worker saat `QUEUE_ENABLED=true`.

Role `scheduler` sebaiknya dijalankan sebagai satu replica per deployment. Jika membutuhkan lebih dari satu replica, aplikasi harus memakai distributed lock Laravel seperti `onOneServer` agar jadwal tidak berjalan ganda.

### Contoh Deployment

Pilih salah satu metode berikut:

- **[Bind mount](https://github.com/indrahulu/laravel-base/blob/master/docs/example/bind-mount/README.md):** source code dan `.env` di-mount dari host; cocok untuk development atau staging.
- **[Image immutable](https://github.com/indrahulu/laravel-base/blob/master/docs/example/immutable/README.md):** source code dan asset frontend dibangun ke dalam image; cocok untuk production.

### Override UID/GID

Default-nya container memakai user `www-data`. Untuk bind mount di Linux host, Anda bisa menyelaraskan UID/GID container dengan user host agar permission file konsisten:

```yaml
environment:
  APP_UID: "1000"
  APP_GID: "1000"
```

Perilaku:

- Jika `APP_UID` dan/atau `APP_GID` diisi, entrypoint akan mengubah UID/GID `www-data` saat startup
- Hanya merapikan permission `${APP_ROOT}/storage` dan `${APP_ROOT}/bootstrap/cache`
- Tidak otomatis `chown` seluruh source tree yang di-mount (sengaja, agar bind mount tidak kena `chown -R` besar)

Untuk immutable image (`COPY`), UID/GID override biasanya tidak diperlukan.

### Boot Hooks

Boot hook dijalankan sebelum service utama start. Default-nya non-aktif dan hanya relevan untuk role `web` dan `all`.

| Flag | Command |
|------|---------|
| `RUN_OPTIMIZE_CLEAR_ON_BOOT=true` | `php artisan optimize:clear` |
| `RUN_STORAGE_LINK_ON_BOOT=true` | `php artisan storage:link` |
| `RUN_MIGRATIONS_ON_BOOT=true` | `php artisan migrate --force` |
| `RUN_SEEDERS_ON_BOOT=true` | `php artisan db:seed --force` |
| `RUN_QUEUE_RESTART_ON_BOOT=true` | `php artisan queue:restart` |

Urutan eksekusi sesuai tabel di atas. Command dijalankan sebagai `www-data`. Jika command gagal, image mencetak warning dan tetap melanjutkan startup. Karena itu `RUN_MIGRATIONS_ON_BOOT=true` cocok untuk development atau single instance; gunakan migration job terpisah untuk deployment multi-replica.

Untuk `RUN_STORAGE_LINK_ON_BOOT=true`, `www-data` harus dapat menulis pada direktori tempat setiap link dibuat, biasanya `${APP_ROOT}/public`. Pada bind mount Linux, selaraskan `APP_UID` dan `APP_GID` dengan pemilik direktori menggunakan hasil `id -u` dan `id -g`, atau atur permission direktori tersebut. Entrypoint tidak mengubah ownership direktori link secara otomatis. Pastikan juga direktori link pada immutable image dapat ditulis oleh `www-data`.

```yaml
environment:
  APP_ROLE: all
  RUN_OPTIMIZE_CLEAR_ON_BOOT: "true"
  RUN_STORAGE_LINK_ON_BOOT: "true"
  RUN_MIGRATIONS_ON_BOOT: "true"
```

### Environment Variables

**App**

| Variable | Default | Deskripsi |
|----------|---------|----------|
| `APP_ROLE` | `web` | Runtime role: `web`, `worker`, `scheduler`, `all` |
| `APP_ROOT` | `/var/www/html` | Path ke Laravel application root |
| `APP_UID` | *(kosong)* | Override UID `www-data` |
| `APP_GID` | *(kosong)* | Override GID `www-data` |
| `APP_HEALTHCHECK_PATH` | *(kosong)* | Optional absolute path untuk HTTP application health probe |
| `TZ` | `Asia/Jakarta` | IANA timezone runtime; dapat di-override tanpa rebuild image |

Entrypoint memvalidasi role, boolean flag, path absolut, UID/GID numerik, nilai PHP-FPM numerik, serta opsi queue numerik sebelum service dimulai. `TZ` harus berupa IANA timezone yang tersedia di image.

Docker healthcheck tetap memeriksa proses internal. Role `web` memeriksa Supervisor, PHP-FPM, dan Nginx. Role `all` juga memeriksa scheduler serta queue worker ketika `QUEUE_ENABLED=true`. Untuk role `web` dan `all`, HTTP application probe hanya dijalankan jika `APP_HEALTHCHECK_PATH` diisi; nilainya diperiksa secara strict tanpa fallback ke `/`. Jika kosong atau tidak diset, probe HTTP dilewati. Untuk menonaktifkan seluruh Docker healthcheck, override pada deployment dengan `healthcheck: disable: true`.

**PHP**

| Variable | Default | Deskripsi |
|----------|---------|----------|
| `PHP_MEMORY_LIMIT` | `512M` | PHP memory limit |
| `PHP_OPCACHE_ENABLE` | `true` | Aktifkan opcache |

PHP menetapkan ceiling `upload_max_filesize=500G` dan `post_max_size=501G`. Keduanya bukan environment variable; limit operasional ditentukan oleh Nginx.

**PHP-FPM**

| Variable | Default | Deskripsi |
|----------|---------|----------|
| `PHP_FPM_PM_MAX_CHILDREN` | `20` | Max worker processes |
| `PHP_FPM_PM_START_SERVERS` | `4` | Jumlah worker saat start |
| `PHP_FPM_PM_MIN_SPARE_SERVERS` | `2` | Min idle workers |
| `PHP_FPM_PM_MAX_SPARE_SERVERS` | `6` | Max idle workers |
| `PHP_FPM_PM_MAX_REQUESTS` | `500` | Max request per worker sebelum restart |

**Nginx**

| Variable | Default | Deskripsi |
|----------|---------|----------|
| `NGINX_CLIENT_MAX_BODY_SIZE` | `5m` | Limit body request Nginx; dapat dinaikkan hingga ceiling PHP |
| `SSL_SELF_SIGNED_ENABLE` | `true` | Aktifkan HTTPS dengan self-signed cert |

Default upload efektif adalah `5 MB` dari Nginx. Untuk upload lebih besar, override `NGINX_CLIENT_MAX_BODY_SIZE` secara eksplisit, maksimal hingga ceiling PHP `500G`/`501G`. Upload besar tetap bergantung pada reverse proxy, timeout, temporary disk, dan storage aplikasi.

**Queue**

| Variable | Default | Deskripsi |
|----------|---------|----------|
| `QUEUE_ENABLED` | `true` | Aktifkan queue worker |
| `QUEUE_CONNECTION` | `database` | Laravel queue connection |
| `QUEUE_NAMES` | `default` | Queue names (comma-separated) |
| `QUEUE_SLEEP` | `3` | Detik tidur jika tidak ada job |
| `QUEUE_TRIES` | `3` | Max retry per job |
| `QUEUE_TIMEOUT` | `90` | Detik timeout per job |
| `QUEUE_MAX_JOBS` | `0` | Max jobs per worker (0 = unlimited) |
| `QUEUE_MAX_TIME` | `0` | Max waktu worker dalam detik (0 = unlimited) |
| `QUEUE_BACKOFF` | `0` | Detik delay antar retry |

**Boot Hooks**

| Variable | Default | Deskripsi |
|----------|---------|----------|
| `RUN_OPTIMIZE_CLEAR_ON_BOOT` | `false` | Jalankan `php artisan optimize:clear` |
| `RUN_STORAGE_LINK_ON_BOOT` | `false` | Jalankan `php artisan storage:link` |
| `RUN_MIGRATIONS_ON_BOOT` | `false` | Jalankan `php artisan migrate --force` |
| `RUN_SEEDERS_ON_BOOT` | `false` | Jalankan `php artisan db:seed --force` |
| `RUN_QUEUE_RESTART_ON_BOOT` | `false` | Jalankan `php artisan queue:restart` |
