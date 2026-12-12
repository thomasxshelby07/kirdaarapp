# पुराने Railway अकाउंट से नए Railway अकाउंट पर shift करना

पूरा काम 5 हिस्सों में है:

1. नए अकाउंट में Postgres और Redis बनाना
2. पुराने Postgres का data निकालना (dump)
3. वो data नए Postgres में डालना (restore)
4. Backend को नए अकाउंट पर deploy करना
5. App और Admin Panel को नए URL पर करना

> Data restore **backend deploy से पहले** करें। Backend पहली बार start होते ही (`synchronize: true`) खाली tables बना देता है, फिर restore में टकराव होता है। अगर backend पहले चल गया हो तो नीचे step 3 का `--clean` वाला तरीका चलेगा।

---

## Step 0 — जो चीज़ें चाहिए

- **Docker Desktop** चालू होना चाहिए (इस PC पर है)। `pg_dump`/`pg_restore` उसी से चलेंगे, अलग से Postgres install नहीं करना।
- Code GitHub पर push होना चाहिए (`thomasxshelby07/kirdaarapp`), क्योंकि Railway वहीं से deploy करेगा।

## Step 1 — नए Railway अकाउंट में Project + Database

1. नए अकाउंट में login → **New Project** → **Empty Project**।
2. Project में **+ Create → Database → Add PostgreSQL**।
3. फिर **+ Create → Database → Add Redis**।
4. अभी backend मत बनाइए (Step 4 में बनाएंगे)।

## Step 2 — पुराने Postgres का data निकालना

1. **पुराने** Railway अकाउंट में जाइए → Postgres service → **Variables** tab।
2. `DATABASE_PUBLIC_URL` की value copy करें। ऐसी दिखेगी:
   `postgresql://postgres:XXXX@xxxx.proxy.rlwy.net:12345/railway`
   (`DATABASE_URL` नहीं — वो internal है, आपके PC से नहीं चलेगा।)
3. पुराने DB का version देख लें (Postgres service → **Data/Query** tab में `select version();`)। नीचे `postgres:18-alpine` image रखी है, जो 18 या उससे पुराने किसी भी version पर चलती है।
4. Project folder (`J:\clients\K CHAT`) में PowerShell खोलकर चलाएँ (URL अपनी डालें):

```powershell
docker run --rm -v "${PWD}:/backup" postgres:18-alpine pg_dump "OLD_DATABASE_PUBLIC_URL" -Fc --no-owner --no-acl -f /backup/kchat_railway.dump
```

अब folder में `kchat_railway.dump` बन जाएगी — यही आपका पूरा backup है। इसे संभाल कर रखें। ये git में commit **ना करें** (इसमें users का data है)।

## Step 3 — नए Postgres में data डालना

1. **नए** अकाउंट में Postgres service → Variables → `DATABASE_PUBLIC_URL` copy करें।
2. चलाएँ:

```powershell
docker run --rm -v "${PWD}:/backup" postgres:18-alpine pg_restore -d "NEW_DATABASE_PUBLIC_URL" --no-owner --no-acl --clean --if-exists /backup/kchat_railway.dump
```

`--clean --if-exists` की वजह से नए DB में पहले से कोई table हो तो वो हटकर पुराने data से बन जाएगी। पहली बार चलाने पर "does not exist" जैसी कुछ warnings आ सकती हैं, उनसे फर्क नहीं पड़ता।

3. Check करें कि data आया या नहीं — दोनों DB पर ये चलाकर numbers मिलाइए:

```powershell
docker run --rm postgres:18-alpine psql "NEW_DATABASE_PUBLIC_URL" -c "select (select count(*) from users) users, (select count(*) from stories) stories, (select count(*) from transactions) txns;"
```

## Step 4 — Backend deploy करना

1. नए project में **+ Create → GitHub Repo** → GitHub connect करके `kirdaarapp` repo चुनें।
2. उस service की **Settings** में:
   - **Root Directory** = `/backend` (Dockerfile वहीं है, Railway अपने आप उसी से build करेगा)
   - **Branch** = `main`
3. **Variables** tab → **Raw Editor**। पुराने अकाउंट की backend service के Variables → Raw Editor से सब copy करके यहाँ paste करें, फिर ये बदलें:

```
DATABASE_URL=${{Postgres.DATABASE_URL}}
REDIS_URL=${{Redis.REDIS_URL}}
JWT_ACCESS_SECRET=<पुराने वाली ही value>
JWT_REFRESH_SECRET=<पुराने वाली ही value>
ADMIN_SECRET=<पुराने वाली ही value>
OPENROUTER_API_KEY=...
OPENROUTER_MODEL=...
RAZORPAY_KEY_ID=...
RAZORPAY_KEY_SECRET=...
RAZORPAY_WEBHOOK_SECRET=...
RAZORPAY_PLAN_199_ID=...
RAZORPAY_PLAN_299_ID=...
CLOUDINARY_CLOUD_NAME=...
CLOUDINARY_UPLOAD_PRESET=...
```

   - `${{Postgres.DATABASE_URL}}` internal network वाला URL है — तेज़ है और इसमें `DB_SSL` की ज़रूरत नहीं।
   - `FIREBASE_*` वाले variables अब ज़रूरी नहीं (app अब phone + JWT से login करता है)।
   - `PORT` खुद ना डालें — Railway अपने आप देता है।
4. **Deploy** करें। Logs में ये line दिखनी चाहिए:
   `K-CHAT NestJS Backend running on port ...`
5. **Settings → Networking → Generate Domain** — नया URL मिलेगा, जैसे `https://kirdaarapp-production-xxxx.up.railway.app`।
6. Test:

```powershell
curl.exe -X POST https://NEW_URL/auth/phone-login -H "Content-Type: application/json" -d '{\"phone\":\"9876543210\"}'
```

JSON में `access_token` आए तो backend ठीक है।

## Step 5 — App और Admin Panel को नए URL पर करना

- **Mobile app:** सिर्फ एक line बदलनी है — `mobile/lib/services/api_service.dart` में `baseUrl`। Socket वाली services भी अब यहीं से URL लेती हैं। फिर नया APK build करें।
- **Admin Panel:** ऊपर API URL वाले box में नया URL डालकर save करें (या `admin-panel/index.html` में default बदल दें)।
- **Razorpay:** अगर Razorpay dashboard में webhook लगा है तो उसका URL नए domain पर बदलें।

## Switch वाले दिन ध्यान रखें

- Dump लेने के बाद पुराने backend पर जो नया data आएगा (नए users, payments), वो नए DB में नहीं जाएगा। इसलिए **final dump उसी समय लें जब switch करना हो**: dump → restore → नया APK release।
- पुराना अकाउंट कुछ दिन चालू रखें जब तक सब verify न हो जाए। उसके बाद ही बंद करें।
- पुराने APK अब भी पुराने URL पर जाएंगे — users को नया APK install करना होगा।
