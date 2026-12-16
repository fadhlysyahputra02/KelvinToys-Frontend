# Panduan Konfigurasi Web Hosting SPA (Path URL Tanpa `#`)

Aplikasi Flutter Web Kelvin Toys menggunakan **Path URL Strategy** (`usePathUrlStrategy()` di `lib/main.dart`) sehingga URL tampil bersih tanpa `#` (misalnya `/masuk`, `/admin/barang`, `/admin/pelanggan/12`).

Karena browser mengirimkan request path tersebut ke web server saat pengguna melakukan **refresh** atau membuka **deep link langsung**, server hosting **harus** dikonfigurasi dengan SPA fallback ke `index.html`.

> **Catatan Penting:** Dokumen ini disiapkan sebagai referensi konfigurasi deployment mendatang. **Jangan menganggap browser refresh pada environment produksi sudah berhasil sebelum diuji langsung pada server hosting yang terpasang.**

---

## 1. Firebase Hosting (`firebase.json`)

Arahkan seluruh route aplikasi frontend ke `/index.html` melalui `rewrites`. File statis yang benar-benar ada di `build/web` (seperti `main.dart.js`, `flutter_bootstrap.js`, `assets/`, `icons/`) tetap dilayani langsung oleh Firebase Hosting sebelum rule `rewrites` dijalankan.

```json
{
  "hosting": {
    "public": "build/web",
    "ignore": [
      "firebase.json",
      "**/.*",
      "**/node_modules/**"
    ],
    "rewrites": [
      {
        "source": "**",
        "destination": "/index.html"
      }
    ],
    "headers": [
      {
        "source": "/index.html",
        "headers": [
          {
            "key": "Cache-Control",
            "value": "no-cache, no-store, must-revalidate"
          }
        ]
      }
    ]
  }
}
```

> **Catatan Jika Backend Berada di Domain/Subdomain Terpisah:** Pastikan `API_BASE_URL` mengarah ke domain backend HTTPS yang berada pada parent domain yang sama dengan frontend (untuk dukungan cookie session Sanctum `HttpOnly` & CSRF), serta konfigurasi CORS/Sanctum/Reverb di backend mengizinkan origin frontend tersebut.

---

## 2. Nginx (Reverse Proxy + Static Frontend)

Pada Nginx, fallback ke `/index.html` **hanya boleh berlaku untuk route frontend**. Jangan pernah mengarahkan endpoint backend (`/api/`, `/sanctum/`, `/broadcasting/`), koneksi WebSocket Reverb (`/app/`), atau file asset yang hilang ke `/index.html`.

Contoh blok `server` Nginx:

```nginx
server {
    listen 443 ssl http2;
    server_name app.kelvintoys.example;

    root /var/www/kelvin-toys-web/build/web;
    index index.html;

    # 1. Proxy endpoint backend API, Sanctum CSRF, & Broadcasting Auth
    location ~ ^/(api|sanctum|broadcasting)(/|$) {
        proxy_pass http://127.0.0.1:8000;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }

    # 2. Proxy WebSocket Laravel Reverb (jangan dialihkan ke index.html!)
    location /app/ {
        proxy_pass http://127.0.0.1:8080;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_read_timeout 60s;
    }

    # 3. File statis & asset Flutter: jika file tidak ada, kembalikan 404 (jangan HTML!)
    location ~* \.(js|mjs|wasm|css|json|png|jpg|jpeg|svg|ico|woff2?|ttf|map)$ {
        try_files $uri =404;
        expires 7d;
        add_header Cache-Control "public, max-age=604800";
    }

    # 4. Pastikan index.html tidak di-cache agresif
    location = /index.html {
        add_header Cache-Control "no-cache, no-store, must-revalidate";
    }

    # 5. SPA fallback hanya untuk route frontend
    location / {
        try_files $uri $uri/ /index.html;
    }
}
```

### Checklist Verifikasi Setelah Deploy Nanti
1. Buka URL langsung di browser (mis. `/admin/barang` dan `/admin/barang/10`) lalu tekan **Refresh (F5)** — pastikan tidak `404` dan tidak muncul HTML error.
2. Cek file asset non-existent (mis. `/assets/tidak-ada.js`) — pastikan mengembalikan `404`, bukan `index.html`.
3. Cek `POST /broadcasting/auth` dan `wss://.../app/<key>` — pastikan tetap mengarah ke backend/Reverb, bukan tertelan SPA fallback.
