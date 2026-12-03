# Vocabify Mobile — Loyiha Auditi va Muammolar Ro'yxati (`problems.md`)

> ## Holat (tekshiruv va tuzatishlardan keyin)
>
> Har bir band kodga qarab qayta tekshirildi. **Tuzatildi:** 1.1, 1.2, 1.3, 1.4, 1.5 (3-qism), 2.2, 2.4 (kesh bilan birlashtirish), 3.1, 3.2 (registrsiz solishtirish), 3.3, 3.4 (bo'sh misol gap), 3.5, 3.6, 4.1 (Battle butunlay olib tashlandi, hujjatlar yangilandi), 4.2, 4.3, 5.1, 5.2 (release imzosi, versiya).
>
> **Noto'g'ri yoki eskirgan da'volar:** 1.5 dagi `signUp()` holati (sessiya yo'q bo'lsa funksiya foydalanuvchini o'rnatmasdan xabar qaytaradi); `AuthScreen` dagi `pushReplacement` (`AuthGate` tekshiruvi bilan himoyalangan); 3.5 dagi balandlik 280 emas 308 edi; `android/key.properties.example` aslida mavjud.
>
> **Ataylab o'zgartirilmadi:** 2.1 (`cardCount` ni qo'lda yangilash: arxitektura qarori, hozir barcha yo'llar yangilaydi), 2.3 (`signed_out` keshini o'qish zararsiz), 2.4 dagi `limit(100)` (bitta sessiya hajmi sifatida qoldirildi), 3.4 da qo'shimcha maydonlarni forma ichida tahrirlash (yangi funksiya), iOS WidgetKit (yangi funksiya).

**Tekshirilgan sana:** 2026-12-03  
**Loyiha:** `vocabify_app` (`1.0.5+6`)  
**Tekshiruv holati:**
- `flutter test` — 48 ta testning barchasi muvaffaqiyatli o'tgan (`All tests passed!`).
- `flutter analyze` — 28 ta `info` darajadagi xabar (27 tasi Flutter 3.50.1 dagi `package:flutter/material.dart` / `cupertino.dart` deprecation xabarlari, 1 tasi `lib/screens/decks/deck_detail_screen.dart:2` dagi keraksiz import).

Ushbu hujjat loyihadagi barcha aniqlangan kamchiliklarni, ularning sababini, ta'sirini va har birini tuzatish uchun aniq bajarilishi kerak bo'lgan ishlarni batafsil bayon qiladi.

---

## Mundarija
1. [Kritik muammolar (Ma'lumotlar bazasi, hisob, ma'lumot yaxlitligi)](#1-kritik-muammolar)
2. [State management va sinxronizatsiya muammolari](#2-state-management-va-sinxronizatsiya-muammolari)
3. [UI/UX va ekran xatolari](#3-uiux-va-ekran-xatolari)
4. [Yarim qolgan / uzilgan funksiyalar va dublikat kod](#4-yarim-qolgan--uzilgan-funksiyalar-va-dublikat-kod)
5. [Google Play Store, xavfsizlik va build muammolari](#5-google-play-store-xavfsizlik-va-build-muammolari)
6. [Amaliy bajarish rejasi (Checklist)](#6-amaliy-bajarish-rejasi-checklist)

---

## 1. Kritik muammolar

### 1.1. Hisobni va to'plam/so'zlarni o'chirish `ON DELETE RESTRICT` tufayli ishlamay qoladi
- **Fayllar:**
  - `supabase/migrations/202610110001_word_battles.sql` (9-qator, 48-qator)
  - `supabase/migrations/202610110002_delete_account.sql` (4–21-qatorlar)
  - `lib/providers/auth_provider.dart` (`deleteAccount`, 202–234-qatorlar)
  - `lib/screens/profile/profile_screen.dart` (`_confirmDeleteAccount`, 219–232-qatorlar)
  - `schema.sql` (1–5-qatorlar)
- **Muammo:**
  - `public.duels.deck_id` ustuni `references public.decks(id) on delete restrict`, `public.duel_answers.word_id` ustuni esa `references public.cards(id) on delete restrict` deb belgilangan.
  - `delete_user_account()` funksiyasi `delete from auth.users where id = v_user_id;` ni bajaradi va izohida barcha bog'liq jadvallar `ON DELETE CASCADE` bilan o'chishi aytilgan.
  - Agar foydalanuvchi yaratgan to'plam yoki karta biror duelda qatnashgan bo'lsa, foydalanuvchi o'z hisobini ham, o'sha to'plam yoki kartani ham o'chira olmaydi — PostgreSQL foreign key xatosi beradi.
  - Bundan tashqari, `AuthProvider.deleteAccount()` RPC xato berganda catch blokida faqat `profiles` jadvalini o'chirishga urinadi (bu `auth.users`, `decks`, `cards` ni o'chirmaydi), lekin `ProfileScreen` baribir *"Hisobingiz va ma'lumotlaringiz butunlay o'chirildi."* degan xabarni chiqaradi.
  - `schema.sql` faylida `202610110002_delete_account.sql` migratsiyasi umuman kiritilmagan.
- **Nima qilish kerak:**
  1. Yangi Supabase migratsiyasi yarating (`202610110003_fix_delete_cascades.sql` yoki shunga o'xshash):
     - `duels.deck_id` va `duel_answers.word_id` uchun foreign key siyosatini biznes mantiqqa moslab `on delete cascade` ga o'tkazing (yoki `delete_user_account()` ichida foydalanuvchi ishtirok etgan `duels` / `duel_answers` larni oldindan tozalang va `deck_id`/`word_id` o'chishini ruxsat bering).
  2. `schema.sql` ga `202610110002_delete_account.sql` (va yangi migratsiya) ni qo'shing.
  3. `AuthProvider.deleteAccount()` ichida RPC muvaffaqiyatsiz bo'lsa `bool` (`false`) yoki xato xabar qaytaring; faqat `profiles` ni o'chirib signOut qilish va *"hisob butunlay o'chirildi"* deb ko'rsatishni to'xtating.

---

### 1.2. `StudyProvider.rate()` da "Again" ("Bilmayman") bosilganda eski holat bilan qayta hisoblash va double-tap bugi
- **Fayl:** `lib/providers/study_provider.dart` (`rate`, 226–335-qatorlar)
- **Muammo:**
  1. `rating == Rating.again` bo'lganda 321-qatorda `_queue.add(card);` yozilgan, ya'ni yangilangan `updatedCard` emas, balki **eski `card`** obyekti navbat oxiriga qo'shiladi. Natijada sessiya oxirida o'sha karta yana chiqqanda, uning `totalReviews`, `correctReviews`, `easeFactor` qiymatlari birinchi urinishdan oldingi holatda bo'ladi va bazadagi `total_reviews` +1/+1 bo'lib noto'g'ri yoziladi (oldingi urinish ustidan yozib yuboriladi).
  2. 314-qatorda `await Future.delayed(const Duration(milliseconds: 280));` davomida `rate()` qayta chaqirilishini to'sadigan flag (`_isRating`) yo'q. `StudyScreen` dagi tugmalar ham bu 280 ms ichida faol turadi — foydalanuvchi ketma-ket 2 marta bossa bitta so'z ikki marta baholanadi.
  3. 379-qatorda `WidgetService.syncFromCardsAndStreak(cards: _queue, streak: newStreak)` chaqirilgan — faqat joriy sessiyadagi `_queue` (masalan, 1 ta to'plam kartalari) yuboriladi, foydalanuvchining barcha kartalari emas. Shu sababli bosh ekran vidjetidagi `widget_due_count` noto'g'ri kamayib qoladi.
- **Nima qilish kerak:**
  1. `_queue.add(updatedCard);` qilib yangilangan kartani navbatga qo'shing (yoki `card` ni `updatedCard` bilan almashtiring).
  2. `StudyProvider` ga `_isRating` (yoki `_isAdvancing`) boolean flag qo'shing: `rate()` boshida `if (_isRating) return; _isRating = true;` qilib, `try/finally` da `false` qiling.
  3. `rate()` ichida `OfflineQueueService.instance.queuedWrite(...)` chaqiruvlarini tartib bilan `await` qiling.
  4. `WidgetService` ni sinxronlashda `CacheService.instance.getCachedAllCards()` (yoki `CardsProvider.allCards`) dan foydalaning.

---

### 1.3. `StatsProvider` da vaqt mintaqasi (UTC vs Local) xatosi
- **Fayl:** `lib/providers/stats_provider.dart` (135–146 va 216–224-qatorlar)
- **Muammo:**
  - `startOfDay` (`DateTime(now.year, now.month, now.day).toIso8601String()`) va `sevenDaysAgo` mahalliy vaqt bo'yicha UTC ofsetsiz (`2026-12-03T00:00:00.000`) yuboriladi. Supabase `timestamptz` ustuni ofsetsiz ISO matnni UTC deb qabul qiladi.
  - 219-qatorda `final k = reviewedAt.substring(0, 10);` serverdan qaytgan UTC sananing birinchi 10 ta belgisini kesib oladi.
  - O'zbekiston vaqti (`UTC+5`) bo'yicha soat `00:00` dan `05:00` gacha bo'lgan barcha takrorlashlar UTC da kechagi sanaga to'g'ri keladi — natijada 7 kunlik grafikda kechagi ustunga tushib qoladi va `reviewsToday` da hisoblanmay qoladi.
- **Nima qilish kerak:**
  1. `startOfDay` va `sevenDaysAgo` ni `.toUtc().toIso8601String()` bilan yuboring (masalan, `DateTime(now.year, now.month, now.day).toUtc().toIso8601String()`).
  2. `reviews7Data` ni guruhlashda `DateTime.tryParse(reviewedAt)?.toLocal()` qilib, keyin `DateFormat('yyyy-MM-dd').format(localDate)` orqali bucket kalitini oling.

---

### 1.4. `OfflineQueueService.queuedWrite` ning `false` natijasi e'tiborsiz qoldirilgan
- **Fayllar:**
  - `lib/core/services/offline_queue_service.dart` (137–154-qatorlar)
  - `lib/providers/auth_provider.dart` (`updateProfile`, 252–270-qatorlar)
  - `lib/providers/decks_provider.dart` (`createDeck`, `deleteDeck`)
  - `lib/providers/cards_provider.dart` (`addCard`, `updateCard`, `deleteCard`, `bulkImportCards`)
  - `lib/screens/profile/profile_screen.dart` (`_handleSave`, 60–82-qatorlar)
- **Muammo:**
  - `queuedWrite()` doimiy server xatolarida (`22xxx`, `23xxx`, `42501` — check constraint, RLS, not-null va h.k.) operatsiyani navbatga ham qo'shmaydi va `false` qaytaradi.
  - Lekin chaqiruvchi metodlar `bool` qiymatni umuman tekshirmaydi:
    - Masalan, `ProfileScreen._handleSave` da `dailyGoal` uchun `1..500` oralig'i validatsiya qilinmaydi (SQL da `check (daily_goal between 1 and 500)` mavjud). Foydalanuvchi `0` yoki `1000` kiritsa, lokal kesh `1000` bo'lib qoladi, Supabase rad etadi (`false`), lekin `AuthProvider.updateProfile` `true` qaytarib ekranda *"Sozlamalar saqlandi ✨"* deb ko'rsatadi.
    - Xuddi shunday, `DecksProvider.createDeck` da nom 120 belgidan uzun bo'lsa (`check (length(btrim(name)) between 1 and 120)`), server rad etadi, lekin UI da to'plam yaratilgandek ko'rinib turaveradi.
- **Nima qilish kerak:**
  1. Barcha providerlarda `final ok = await OfflineQueueService.instance.queuedWrite(...)` natijasini tekshiring; `false` bo'lsa optimistik o'zgarishni orqaga qaytaring (rollback) va UI ga xato holatini bildiring.
  2. `ProfileScreen` da `daily_goal` uchun `1..500`, `DecksScreen` da to'plam nomi uchun `1..120` belgi validatsiyasini form darajasida qo'shing.

---

### 1.5. Email tasdiqlash holati (`isAuthenticated`) va `AuthGate` navigatsiya xatosi
- **Fayllar:**
  - `lib/providers/auth_provider.dart` (25, 146–181-qatorlar)
  - `lib/screens/auth/auth_screen.dart` (70–73, 106–108-qatorlar)
  - `lib/main.dart` (`AuthGate`, 116–159-qatorlar)
- **Muammo:**
  - `AuthProvider.isAuthenticated` faqat `_user != null` ni tekshiradi (`_session != null` ni emas). Supabase da "Confirm email" yoqilgan bo'lsa, `signUp()` `user != null`, lekin `session == null` qaytaradi. Ilova esa foydalanuvchini tizimga kirgan deb hisoblab `MainNavigationScreen` ga o'tkazib yuboradi (JWT token yo'q bo'lgani uchun barcha so'rovlar ishlamaydi).
  - `AuthScreen` ichida `Navigator.of(context).pushReplacement(..., MainNavigationScreen())` chaqiriladi — bu `AuthGate` ni widget daraxtidan butunlay almashtirib yuboradi.
  - Agar `onAuthStateChange` orqali sessiya kutilmaganda tugasa (`SIGNED_OUT`), `DecksProvider`, `CardsProvider`, `StatsProvider`, `StudyProvider`, `QuizProvider` xotiradagi ma'lumotlari tozalanmay qoladi (hozir ular faqat `ProfileScreen` dagi chiqish tugmasida qo'lda `clear()` qilinadi).
- **Nima qilish kerak:**
  1. `isAuthenticated => _user != null && _session != null` qiling. `signUp()` da `res.session == null` bo'lsa, foydalanuvchiga *"Emailingizga tasdiqlash havolasi yuborildi"* degan xabarni ko'rsating.
  2. `AuthScreen` dagi qo'lda `Navigator.pushReplacement(..., MainNavigationScreen())` ni olib tashlang — `AuthGate` `AuthProvider` ni kuzatib o'zi avtomatik almashtirsin.
  3. `AuthGate` yoki `main.dart` darajasida user `null` ga tushganda barcha ma'lumot providerlarini (`clear()`) tozalaydigan mexanizm qo'shing.

---

## 2. State management va sinxronizatsiya muammolari

### 2.1. `DecksProvider.cardCount` qo'lda hisoblanishi sababli sinxronizatsiyadan chiqib ketishi
- **Fayllar:** `lib/providers/decks_provider.dart` (165–175), `lib/screens/decks/card_form_screen.dart`, `lib/screens/decks/deck_detail_screen.dart`, `lib/screens/bulk_import/bulk_import_screen.dart`, `lib/screens/ai_import/ai_import_screen.dart`
- **Muammo:** Har bir ekran karta qo'shganda/o'chirganda `decksProv.updateCardCount(deckId, delta)` ni qo'lda chaqirishiga tayanilgan. Oflayn o'chirish, xato yuz berganda yoki biror ekranda unutib qoldirilganda `deck.cardCount` haqiqiy kartalar sonidan farq qilib qoladi.
- **Nima qilish kerak:** `DecksProvider` `CardsProvider` dagi kartalar ro'yxati bilan muvofiqlashadigan yagona hisoblash/yangilash usuliga o'ting yoki karta amallari (`addCard`, `deleteCard`, `bulkImportCards`) muvaffaqiyatiga qarab count ni markazlashtirilgan holda yangilang.

### 2.2. Karta qo'shish/o'zgartirish/Viktorinadan keyin `HomeScreen` va `StatsProvider` eskirib qolishi
- **Fayllar:** `lib/providers/quiz_provider.dart` (240–247), `lib/screens/home/home_screen.dart` (54–59), `lib/screens/study/study_screen.dart` (155, 1223)
- **Muammo:**
  - `QuizProvider._finishQuiz()` `CacheService` ni yangilaydi, lekin `CardsProvider` xotirasidagi `_allCards` va `_deckCards` ro'yxatlarini yangilamaydi hamda `StatsProvider` ni yangilamaydi.
  - `StudyScreen` dan foydalanuvchi o'rtada orqaga (`AppBar` back tugmasi) chiqib ketsa ham `StatsProvider` yangilanmaydi.
  - Natijada `HomeScreen` va `StatsScreen` dagi `dueToday`, `reviewsToday`, `accuracy` qiymatlari foydalanuvchi qo'lda refresh qilmaguncha eski holatda qoladi.
- **Nima qilish kerak:**
  - `CardsProvider` da `updateLocalCardStats(...)` yoki `applyReviewUpdate(...)` metodini qo'shing va `StudyProvider` / `QuizProvider` tugaganda uni chaqiring.
  - `StudyScreen` va `QuizPlayScreen` yopilganda (yoki `StatsProvider` da lokal delta / `loadStats(force: true)` orqali) statistikani yangilang.

### 2.3. Startapda kesh izolyatsiyasi (`CacheService.activateUser`) kech ishga tushishi
- **Fayl:** `lib/main.dart` (47–77-qatorlar), `lib/providers/decks_provider.dart` (33–43), `lib/providers/cards_provider.dart` (47–57), `lib/providers/stats_provider.dart` (33–43)
- **Muammo:** `DecksProvider`, `CardsProvider`, `StatsProvider` konstruktorlarida darhol `_loadFromCache()` ni chaqiradi. Ammo `CacheService.instance.activateUser(userId)` faqat `_initializeCoreServicesAfterFirstFrame()` ichida (birinchi kadr chizilgandan keyin) chaqiriladi. Shu sababli konstruktorlardagi `_loadFromCache()` doim `signed_out` scope dan o'qib oladi.
- **Nima qilish kerak:** Konstruktordagi foydasiz `signed_out` kesh o'qishni olib tashlang yoki kesh yuklashni `AuthProvider` `activateUser(userId)` ni bajargandan keyin boshlang.

### 2.4. `StudyProvider.initSession` da 100 ta karta limiti va oflayn navbat to'qnashuvi
- **Fayl:** `lib/providers/study_provider.dart` (132–168-qatorlar)
- **Muammo:**
  - Supabase so'rovida `.limit(100)` qat'iy qo'yilgan — agar foydalanuvchida bugun takrorlanadigan 100 dan ortiq so'z bo'lsa (yoki "Barchasini ko'rish" rejimi yoqilgan bo'lsa), 100 tadan keyingilari ko'rinmaydi.
  - Oflayn rejimda takrorlangan, lekin hali outbox dan serverga yuborilmagan kartalar bo'lsa, Supabase dan kelgan eski `due_date` li ro'yxat lokal `_queue` ni ustidan yozib yuboradi va foydalanuvchi hozirgina yodlagan so'zini yana ko'radi.
- **Nima qilish kerak:** Outbox da kutayotgan `cards` yangilanishlari bo'lsa, serverdan kelgan natija bilan birlashtiring (yoki avval `flushQueue()` ni kutib keyin yuklang); 100 talik limitni sahifalash yoki foydalanuvchiga ko'rsatish bilan almashtiring.

---

## 3. UI/UX va ekran xatolari

### 3.1. `QuizPlayScreen` da navigatsiya tsikli va TTS til xatosi
- **Fayl:** `lib/screens/quiz/quiz_play_screen.dart` (45–60 va 241–245-qatorlar)
- **Muammo:**
  - `if (quiz.isQuizFinished)` blokida `build()` ichidan `addPostFrameCallback` bilan `Navigator.pushReplacement` chaqirilgan. Biror state o'zgarishi sababli widget qayta `build` bo'lib qolsa, `pushReplacement` bir necha marta ishga tushib ketishi mumkin.
  - `UZ → EN` yo'nalishida savol o'zbekcha so'z bo'ladi, lekin TTS tugmasi `TtsService.instance.speak(speakWord)` ni `en-US` tilida o'qiydi (`lang: 'tr-TR'` yoki mos til berilmagan).
- **Nima qilish kerak:**
  1. `_hasNavigatedToResults` boolean flag qo'shing (`if (quiz.isQuizFinished && !_hasNavigatedToResults)`).
  2. `QuizPlayScreen` da `quiz.direction == 'uz-en'` bo'lsa TTS tilini moslang (yoki `TtsService` dagi kabi `tr-TR` bilan o'qing / o'zbekcha savolga TTS tugmasini yashiring).

### 3.2. `QuizProvider` da kam variantlar va registrga sezgir tekshiruv
- **Fayl:** `lib/providers/quiz_provider.dart` (107–119 va 168-qatorlar)
- **Muammo:**
  - To'plamda 4+ karta bo'lsa-yu, ularning tarjimalari bir xil bo'lsa (yoki bo'sh bo'lsa), `wrongAnswerSet` 3 ta variant yig'a olmaydi va savol 1–3 ta variant bilan chiqadi.
  - `selectOption`: `option == q.correctAnswer` registrga sezgir (`"Apple" != "apple"`).
- **Nima qilish kerak:** Quiz boshlashdan oldin kamida 4 ta unikal tarjima/so'z borligini tekshiring (SQL dagi `create_duel` ga o'xshash) va tekshiruvni `.trim().toLowerCase()` bilan solishtiring.

### 3.3. `StudyScreen` dagi 3 ta muammo (Talaffuz slashlari, "Yana" tugmasi, Yozish maydoni)
- **Fayl:** `lib/screens/study/study_screen.dart` (475, 773–780, 1200–1204-qatorlar)
- **Muammo:**
  1. 475-qatorda `'/${card.pronunciation}/'` ko'rsatiladi. `AiService` esa talaffuzni `/ˈmiːtɪŋ/` shaklida slash bilan saqlaydi, natijada ekranda `//ˈmiːtɪŋ//` chiqadi.
  2. 1200-qatorda yakuniy ekrandagi **"Yana"** tugmasi `initSession` ni `forceAllCards: widget.forceAllCards` va `customCards: widget.customCards` ni bermasdan chaqiradi. Natijada "Barchasini ko'rish" yoki "Aralash sinov" dan kelgan foydalanuvchi "Yana" ni bossa bo'sh ekran ko'radi.
  3. Rejim almashtirilganda (`Kartochka` ↔ `Yozish`) yoki "Yana" bosilganda `_typingInputController.clear()` chaqirilmaydi.
- **Nima qilish kerak:**
  1. Talaffuzni formatlashda oldi va orqasidagi ortiqcha `/` larni tozalab bitta `/.../` qilib ko'rsating.
  2. "Yana" tugmasida `forceAllCards: widget.forceAllCards`, `customCards: widget.customCards` ni uzating hamda `_typingInputController.clear()` va `_flipController.reset()` ni bajaring.
  3. `setTypingMode` ga o'tilganda `_typingInputController.clear()` qiling.

### 3.4. `CardFormModal` da tahrirlash cheklovlari
- **Fayllar:** `lib/screens/decks/card_form_screen.dart`, `lib/providers/cards_provider.dart` (249–303), `lib/models/card_model.dart` (109–150)
- **Muammo:**
  - `CardModel.copyWith()` `exampleSentence ?? this.exampleSentence` ishlatgani uchun `null` berib misol gapni o'chirib bo'lmaydi, bo'sh matn berilsa `""` saqlanadi (`null` o'rniga).
  - AI orqali qo'shilgan `pronunciation`, `definition`, `synonyms`, `antonyms` maydonlarini karta tahrirlash formasida ko'rish yoki o'zgartirish imkoni yo'q.
- **Nima qilish kerak:**
  - `updateCard` da bo'sh satrni `null` ga aylantiring va `CardModel.copyWith` da nullable maydonlarni tozalash (`clearExampleSentence` yoki sentinel qiymat) imkonini qo'shing.
  - Karta tahrirlash/qo'shish modaliga ixtiyoriy qo'shimcha maydonlarni (talaffuz, ta'rif, sinonim/antonim) qo'shishni ko'rib chiqing.

### 3.5. `AuthScreen` da fixed height overflow
- **Fayl:** `lib/screens/auth/auth_screen.dart` (235–237-qatorlar)
- **Muammo:** `TabBarView` ga `SizedBox(height: 280)` berilgan. "Ro'yxatdan o'tish" tabida 3 ta `TextFormField` bor — barchasida validatsiya xatosi chiqsa yoki foydalanuvchi telefonida tizim shrifti katta bo'lsa, pastki tugma ekrandan toshib ketadi (`RenderFlex overflowed`).
- **Nima qilish kerak:** Fixed `SizedBox(height: 280)` o'rniga `AnimatedSize` / `TabBarView` o'rniga `_selectedTab` bo'yicha moslashuvchan balandlikdagi form ko'rsating (xuddi `CardFormModal` dagi kabi).

### 3.6. Bildirishnoma ruxsati rad etilganda noto'g'ri Snackbar ko'rsatilishi
- **Fayl:** `lib/screens/profile/profile_screen.dart` (834–852-qatorlar)
- **Muammo:** Switch yoqilganda `NotificationService.instance.scheduleDailyReminder(...)` ruxsat berilmasa `_enabled = false` qoldiradi, lekin `ProfileScreen` baribir yashil rangda *"Eslatmalar yoqildi! 🔔"* xabarini chiqaradi.
- **Nima qilish kerak:** `scheduleDailyReminder()` `Future<bool>` qaytarsin (`true` = rejalashtirildi, `false` = ruxsat rad etildi) va `ProfileScreen` shunga qarab muvaffaqiyat yoki ogohlantirish xabarini ko'rsatsin.

---

## 4. Yarim qolgan / uzilgan funksiyalar va dublikat kod

### 4.1. "So'z jangi" (Word Battle 1v1) UI/servisi yo'q
- **Fayllar:** `supabase/migrations/202610110001_word_battles.sql`, `pubspec.yaml` (2-qator), `PLAY_STORE_GUIDE.md` (69-qator), `PRIVACY_POLICY.md` (21-qator)
- **Muammo:** SQL sxema, RPC funksiyalar (`create_duel`, `get_duel_questions`, `submit_duel_answers`, `list_duels`, `search_battle_opponent`) to'liq yozilgan va ilova tavsiflarida asosiy funksiya sifatida reklama qilingan, biroq `lib/` ichida Word Battle uchun birorta ham model, provider yoki ekran yo'q.
- **Nima qilish kerak:**
  - **Variant A:** Word Battle ekranlarini (Lobby, Raqib qidirish, 10 savollik jang, Natijalar) Flutterda amalga oshiring.
  - **Variant B:** Agar hozircha chiqarilmasa, `PLAY_STORE_GUIDE.md`, `PRIVACY_POLICY.md` va `pubspec.yaml` tavsiflaridan ushbu funksiyani vaqtincha olib tashlang (aks holda Play Store moderatorlari va foydalanuvchilarda e'tiroz tug'iladi).

### 4.2. Home Widget deep link (`vocabify://study`) ishlamaydi va iOS vidjeti yo'q
- **Fayllar:**
  - `android/app/src/main/kotlin/com/vocabify/vocabify_app/VocabifyWidgetProvider.kt` (23–27-qatorlar)
  - `android/app/src/main/AndroidManifest.xml` (35–40-qatorlar)
  - `lib/core/services/widget_service.dart` (99–106-qatorlar)
  - `ios/Runner/Info.plist`
- **Muammo:**
  - Android vidjeti bosilganda ilovani `vocabify://study` URI bilan ochadi, lekin `WidgetService.getLaunchUri()` ilovaning hech qayerida chaqirilmagan (vidjetdan kirganda to'g'ri `StudyScreen` ga o'tmaydi).
  - `ios/Runner/Info.plist` da `CFBundleURLTypes` (`vocabify` scheme) va `ios/` da WidgetKit extension yo'q.
- **Nima qilish kerak:**
  1. `MainNavigationScreen` (yoki `AuthGate`) da `WidgetService.getLaunchUri()` va `HomeWidget.widgetClicked` streamini tinglab, `vocabify://study` kelganda `StudyScreen` ni oching.
  2. iOS uchun `Info.plist` ga `CFBundleURLTypes` (`vocabify`) qo'shing (va iOS vidjet kerak bo'lsa WidgetKit target yarating).

### 4.3. O'lik kod va dublikatlar
- **Fayllar:**
  - `lib/providers/cards_provider.dart` (`generateWordInfoWithAI`, 402–416-qatorlar) — `supabase/functions/ai-card-helper` mavjud emas va metod hech qayerda chaqirilmaydi.
  - `lib/screens/decks/card_form_screen.dart` (`CardFormScreen` klassi, 1067–1085-qatorlar) — ishlatilmaydi.
  - `lib/screens/decks/card_form_screen.dart` va `lib/screens/bulk_import/bulk_import_screen.dart` — `_sampleJson`, `_aiPromptTemplate`, `_showPromptDialog`, `_cleanAndParseJson` deyarli 100% takrorlangan (~150 qator dublikat).
  - `lib/screens/decks/deck_detail_screen.dart` (2-qator) — keraksiz `import 'package:flutter/rendering.dart';`.
- **Nima qilish kerak:**
  1. `generateWordInfoWithAI` va `CardFormScreen` ni olib tashlang.
  2. JSON import parser va AI prompt dialogini umumiy helper/widget ga (masalan `lib/core/utils/json_import_helper.dart` va `lib/widgets/ai_prompt_dialog.dart`) chiqaring.
  3. Keraksiz importni o'chiring.

---

## 5. Google Play Store, xavfsizlik va build muammolari

### 5.1. `PRIVACY_POLICY.md` amaldagi ilova ruxsatlari va uchinchi tomon xizmatlariga zid
- **Fayllar:**
  - `PRIVACY_POLICY.md` (41–57-qatorlar)
  - `android/app/src/main/AndroidManifest.xml` (7-qator)
  - `ios/Runner/Info.plist` (9–12-qatorlar)
  - `lib/screens/ai_import/ai_import_screen.dart` (148–199-qatorlar)
  - `lib/core/services/ai_service.dart`
- **Muammo:**
  - `PRIVACY_POLICY.md` da *"Ilova geolokatsiya, kamera, kontaktlar yoki mikrofon kabi shaxsiy ruxsatnomalarni talab qilmaydi"* deb yozilgan. Aslida esa `AndroidManifest.xml` da `CAMERA` ruxsati, `Info.plist` da kamera va galereya ruxsatlari bor hamda AI rasm importida ishlatiladi.
  - Siyosatning "Uchinchi Tomon Xizmatlari" bo'limida faqat Supabase Inc. ko'rsatilgan, ammo foydalanuvchi AI importni ishlatsa, rasm va matn so'rovlari **Groq** (`api.groq.com`) yoki **Google Gemini** (`generativelanguage.googleapis.com`) serverlariga yuborilishi aytilmagan.
- **Nima qilish kerak:**
  - `PRIVACY_POLICY.md` ni yangilang:
    1. Kamera va galereya ruxsatnomalari faqat foydalanuvchi o'zi rasm orqali so'z kiritishni tanlaganda ishlatilishini aniq yozing.
    2. Foydalanuvchi o'z API kaliti bilan Groq / Google Gemini xizmatlaridan foydalanganda yuborilgan rasm va matnlar o'sha xizmatlarga uzatilishini (va API kalitlari faqat qurilmaning shifrlangan xotirasida saqlanishini) ko'rsating.
  - Google Play Console dagi **Data Safety** anketasini ham shunga moslab to'ldiring.

### 5.2. Android release signing fallback va konfiguratsiya nomuvofiqliklari
- **Fayllar:**
  - `android/app/build.gradle.kts` (44–55-qatorlar)
  - `PLAY_STORE_GUIDE.md` (27, 50-qatorlar)
  - `lib/screens/splash/splash_screen.dart` (284-qator)
  - `pubspec.yaml` (19-qator)
- **Muammo:**
  - `build.gradle.kts` da `android/key.properties` bo'lmasa `release` build jim **debug kaliti** bilan imzolanadi (`signingConfigs.getByName("debug")`). Play Store uchun noto'g'ri imzolangan AAB chiqib ketish xavfi bor.
  - `PLAY_STORE_GUIDE.md` da tilga olingan `android/key.properties.example` fayli loyihada mavjud emas.
  - Versiyalar 3 joyda 3 xil: `pubspec.yaml` (`1.0.5+6`), `splash_screen.dart` (`v1.0.0 • Offline Ready`), `PLAY_STORE_GUIDE.md` (`1.0.3+4`).
  - `git status` da `android/gradle/wrapper/gradle-wrapper.properties` (Gradle 9.5.0), `android/settings.gradle.kts` (AGP 9.3.1, Kotlin 2.4.20) da commit qilinmagan o'zgarishlar va untracked `android/build/` papkasi turibdi.
- **Nima qilish kerak:**
  1. `android/key.properties.example` faylini yarating va `build.gradle.kts` da `release` build uchun `key.properties` bo'lmasa debug kalitga tushish o'rniga aniq ogohlantirish/xato beradigan qiling (yoki `isReleaseTask` tekshiruvi qo'shing).
  2. `SplashScreen` dagi versiyani `pubspec.yaml` bilan moslang (yoki `package_info_plus` orqali dinamik oling) va `PLAY_STORE_GUIDE.md` ni yangilang.
  3. Android Gradle/AGP o'zgarishlari ataylab qilingan bo'lsa test build (`flutter build apk --debug` / `appbundle`) bilan tekshirib commit qiling, `android/build/` ni tozalang.

---

## 6. Amaliy bajarish rejasi (Checklist)

### 1-bosqich: Kritik backend va ma'lumot xatolari
- [ ] `supabase/migrations/` da `duels.deck_id` va `duel_answers.word_id` uchun `ON DELETE CASCADE` (yoki `delete_user_account()` da tozalash) migratsiyasini qo'shish va `schema.sql` ni yangilash.
- [ ] `AuthProvider.deleteAccount()` va `ProfileScreen` da xatolik holatini yashirmaslik.
- [ ] `AuthProvider.isAuthenticated` da `_session != null` tekshiruvi, `AuthScreen` dagi `pushReplacement` ni olib tashlash va logout/session-expired holatida barcha providerlarni tozalash.
- [ ] `StudyProvider.rate()` da `updatedCard` ni qayta navbatga qo'shish, `_isRating` double-tap himoyasi, `queuedWrite` larni `await` qilish va widgetni barcha kartalar bilan sinxronlash.
- [ ] `StatsProvider` da `startOfDay`, `sevenDaysAgo` va `reviewedAt` ni local timezone ga to'g'rilash.
- [ ] Barcha providerlarda `OfflineQueueService.queuedWrite()` natijasini tekshirish hamda `ProfileScreen` (`1..500`) va `DecksScreen` (`1..120`) validatsiyalarini qo'shish.

### 2-bosqich: UI/UX va funksional tuzatishlar
- [ ] `QuizPlayScreen`: `pushReplacement` guard + TTS tilini `uz-en` uchun moslash; `QuizProvider`: kamida 4 ta unikal variant va case-insensitive tekshiruv, `CardsProvider` bilan sinxronlash.
- [ ] `StudyScreen`: talaffuzdagi `//...//` ni tuzatish, "Yana" tugmasiga `forceAllCards`/`customCards` uzatish, `_typingInputController` ni rejim almashganda tozalash.
- [ ] `CardFormModal` / `CardsProvider.updateCard`: bo'sh misol gapni `null` qilib saqlash.
- [ ] `AuthScreen`: `TabBarView` dagi qat'iy `height: 280` overflow ni bartaraf etish.
- [ ] `ProfileScreen` + `NotificationService`: ruxsat rad etilganda *"Eslatmalar yoqildi"* xabarini chiqarmaslik.
- [ ] `WidgetService.getLaunchUri()` va `HomeWidget.widgetClicked` ni ilovaga ulash (`vocabify://study`).
- [ ] `StatsProvider` va `HomeScreen` ni Quiz, Study (back tugmasi) va karta qo'shish/o'chirishdan keyin avtomatik yangilash.

### 3-bosqich: Tozalash, hujjatlar va Play Store
- [ ] Word Battle bo'yicha qaror qabul qilish (yoki UI ni qurish, yoki hujjatlardan olib tashlash).
- [ ] `PRIVACY_POLICY.md` ni kamera, galereya, Groq va Gemini bo'yicha yangilash.
- [ ] `CardsProvider.generateWordInfoWithAI`, `CardFormScreen`, `CustomStudyModal` dagi o'lik controllerlar va dublikat JSON import kodini tozalash.
- [ ] `deck_detail_screen.dart:2` dagi keraksiz importni olib tashlash.
- [ ] `android/key.properties.example` qo'shish, `build.gradle.kts` release signing xavfsizligini to'g'rilash va versiyalarni bir xil (`1.0.5+6`) holatga keltirish.
- [ ] Yakunda barcha o'zgarishlardan keyin `flutter analyze` va `flutter test` ni qayta ishga tushirib tasdiqlash.
