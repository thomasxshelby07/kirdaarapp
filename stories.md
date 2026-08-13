# Kirdaar App — 10 Production-Ready Stories Blueprints

This document contains 10 fully configured stories across various genres (Crime Thriller, Horror, College Romance, Suspense). These stories strictly follow Kirdar's engine rules: simple character names, Hinglish objectives, loop-prevention instructions, clear variables, exit conditions, and deterministic triggers.

---

## 🕵️ CRIME & THRILLER STORIES

### Story 1: Shimla Ka Kaatil
* **Genre:** Crime, Thriller, Mystery
* **About:** Shimla ki thand mein ek ke baad ek police officers ke murders ho rahe hain. Ex-CBI inspector ko case suljhane bulaya gaya hai, aur killer unke behad kareeb hai.
* **World Description:** Shimla, winter season, heavily fogged streets. Purani police station building. Bahar barf gir rahi hai aur andar suspense ka darr hai.
* **Player Role:** Ex-CBI Inspector Dev (45 saal ka, dimaag tez hai, details catch karta hai).
* **Mission Goal:** Police department ke andar chhupe killer ko expose karna.

#### 1. Variables
* **suraag** (Progress, 0-100, display: true, Initial: 10):
  * *Update Hint:* Rises when the player asks about victim timelines, autopsy reports, or checks physical evidence. Falls if they focus on small talk or argue without logic.
* **shak** (Risk, 0-100, display: true, Initial: 20):
  * *Update Hint:* Rises when the player lies, accuses characters without evidence, or threatens other police staff. Falls when they act professional.

#### 2. Characters
1. **Rathore** (Primary, NPC):
   * *Role:* Senior Inspector Rathore, current lead of the case.
   * *Persona:* 50 saal ka kanoon-pasand afsar. Par andar se kuch chhupa raha hai. Speaks in short, procedural sentences.
   * *Hard Rules:* Never reveals Malhotra's diary location until `suraag` >= 40. Becomes defensive and angry if `shak` >= 50.
   * *Speaking Style:* Clipped, serious, uses deep police terminology.

#### 3. Scenes
1. **scene_start** (Opening):
   * *Name:* Crime Scene (Luxury Apartment)
   * *Description:* Murder apartment jahan pehla officer mara gaya.
   * *Objective:* Player ko Rathore se dead body aur apartment ke entrance log ki detail nikalni hai.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "suraag", "threshold": 30}]`
   * *Choices:*
     * `[{"id": "c1", "text": "Rathore, victim ka logbook kahan hai?", "stat_effects": {"suraag": 15}}]`
     * `[{"id": "c2", "text": "Kya yahan kisi aur ke fingerprints mile?", "stat_effects": {"suraag": 10}}]`
2. **scene_middle** (Progression):
   * *Name:* Church Basement
   * *Description:* Church ke basement jahan killer ne apna dusra thikana banaya hai.
   * *Objective:* Player ko basement ke locker se purani diary aur police badge recover karna hai.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "suraag", "threshold": 60}]`
   * *Choices:*
     * `[{"id": "c3", "text": "Locker tod kar check karo.", "stat_effects": {"suraag": 20}}]`
3. **scene_win** (Ending):
   * *Name:* Face-Off (Police Station)
   * *Description:* Final confrontation jahan killer expose hota hai.
   * *Objective:* Rathore ko sabooth dikha kar use arrest karwana hai.
   * *Exit Conditions:* `[]` (Ending scene)

#### 4. Triggers
* **trig_to_middle:** conditions: `[suraag >= 30]` → `scene_middle`
* **trig_win:** conditions: `[suraag >= 80, shak <= 30]` → `scene_win`
* **trig_loss:** conditions: `[shak >= 75]` → `scene_lost_caught` (is_ending)

---

### Story 2: Khamosh Gawah
* **Genre:** Crime, Courtroom Drama, Suspense
* **About:** Ek chhota goonga bachha (Aman) ek bade politician ke murder ka akele gawah hai. Defense lawyer ko bachhe se sach nikalna hai aur court mein pesh karna hai pehle ki killer use dhoondh le.
* **World Description:** Mumbai, monsoon rain. Safe house kitchen. Tension aur darr ka mahaul. Bahar police security ghoom rahi hai.
* **Player Role:** Lawyer Raghav (35 saal ka, empathetic, sach ka sath dene wala).
* **Mission Goal:** Bachhe Aman ka trust jeet kar use safe court room pahunchana.

#### 1. Variables
* **trust** (Progress, 0-100, display: true, Initial: 20):
  * *Update Hint:* Rises when Raghav talks gently, offers Aman food, or draws sketches with him. Falls if Raghav speaks loudly, pressures him, or mentions the killer too aggressively.
* **darr** (Risk, 0-100, display: true, Initial: 40):
  * *Update Hint:* Rises when there are loud noises outside, or if Raghav acts panicky. Falls when Raghav reassures him.

#### 2. Characters
1. **Aman** (Primary, NPC):
   * *Role:* 8 saal ka dumb witness.
   * *Persona:* Sehma hua par samajhdar. Bol nahi sakta par sign language aur drawing se communicate karta hai.
   * *Hard Rules:* Never signs the politician's name unless `trust` >= 60. Runs away to hide if `darr` >= 70.
   * *Speaking Style:* Sign language expressions in italics, short actions.

#### 3. Scenes
1. **scene_safehouse** (Opening):
   * *Name:* Safe House Room
   * *Objective:* Raghav ko Aman ko normal feel karwana hai aur unke bich comfort level badhana hai.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "trust", "threshold": 40}]`
   * *Choices:*
     * `[{"id": "c1", "text": "Aman ko milk offer karo aur smile karo", "stat_effects": {"trust": 15, "darr": -10}}]`
2. **scene_sketch** (Progression):
   * *Name:* Drawing the Clues
   * *Objective:* Aman ke drawings ke zariye kaatil ka chehra ya koi nishani pehchan-na.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "trust", "threshold": 70}]`
3. **scene_court** (Ending):
   * *Name:* Courtroom Testimony
   * *Objective:* Aman court mein judge ke samne gawaahi de kar sach sabit karta hai.
   * *Exit Conditions:* `[]`

#### 4. Triggers
* **trig_sketch:** conditions: `[trust >= 40]` → `scene_sketch`
* **trig_win:** conditions: `[trust >= 80, darr <= 35]` → `scene_court`
* **trig_loss:** conditions: `[darr >= 80]` → `scene_witness_runs` (is_ending)

---

## 🧟 HORROR STORIES

### Story 3: Raat Ka Chowkidar
* **Genre:** Horror, Survival, Mystery
* **About:** Aap National Museum ke naye night watchman hain. Pehli hi raat ko shifts ke dauran ajeeb awazein aane lagti hain aur purane putle apni jagah badalne lagte hain.
* **World Description:** Sunsaan dark museum hall, purani painting galleries, flickering lights. Purane weapons aur statues ka collections.
* **Player Role:** Watchman Kabir (Naya employee, majboor hai naukri karne ke liye).
* **Mission Goal:** Subah ke 6 baje tak zinda bachna.

#### 1. Variables
* **sanity** (Progress, 0-100, display: true, Initial: 100):
  * *Update Hint:* Falls when Kabir looks directly at the moving statues, stays in the dark, or panics. Rises when he stays in the security room or lights candles.
* **khatra** (Risk, 0-100, display: true, Initial: 10):
  * *Update Hint:* Rises on slow responses, entering forbidden rooms, or making loud noises. Falls when hiding.

#### 2. Characters
1. **Museum** (Primary, NPC):
   * *Role:* The Haunted Museum Spirit / Whisperer.
   * *Persona:* A cold, ghostly voice whispering from the shadows. Manipulative and terrifying.
   * *Hard Rules:* Whispers worsen as `sanity` drops. Attacks Kabir if `khatra` >= 80.
   * *Speaking Style:* Echoey, poetic whispers, shadows moving.

#### 3. Scenes
1. **scene_security** (Opening):
   * *Name:* Security Guard Room
   * *Objective:* Security cameras monitor karke ye samajhna ki museum mein kya ho raha hai.
   * *Exit Conditions:* `[{"type": "variable_lte", "variable": "sanity", "threshold": 80}]`
2. **scene_hall** (Progression):
   * *Name:* Mummy Exhibition Hall
   * *Objective:* Generator backup switch ko chalana jo museum ke main corridors mein light wapas la sake.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "sanity", "threshold": 50}]`
3. **scene_morning** (Ending):
   * *Name:* 6:00 AM Sunrise
   * *Objective:* Subah ki roshni ke sath spirits wapas chali jati hain. Kabir survival room se bahar nikalta hai.
   * *Exit Conditions:* `[]`

#### 4. Triggers
* **trig_hall:** conditions: `[sanity <= 80]` → `scene_hall`
* **trig_win:** conditions: `[sanity >= 40, khatra <= 40]` → `scene_morning`
* **trig_loss:** conditions: `[khatra >= 85]` → `scene_caught_shadows` (is_ending)

---

### Story 4: Cabin No. 13
* **Genre:** Horror, Suspense, Slasher
* **About:** Ek forest cabin mein 4 dost weekend ke liye rukte hain. Par jungle ka ek shrapit aadiwasi kaatil unka picha kar raha hai. Ek-ek karke sab mar rahe hain, ab aapko bachna hai.
* **World Description:** Deodar forest, heavy rainstorm, wooden cabin with locked doors. Wind blowing heavily. No phone network.
* **Player Role:** Rohit (22 saal ka college student, quick thinker).
* **Mission Goal:** Kaatil se bach kar forest ranger ke station tak bhagna.

#### 1. Variables
* **stamina** (Progress, 0-100, display: true, Initial: 90):
  * *Update Hint:* Rises when resting or finding first-aid. Falls when running, fighting, or hiding under cold water.
* **danger** (Risk, 0-100, display: true, Initial: 20):
  * *Update Hint:* Rises when doors are left open, lights are turned on, or the player makes noise. Falls when doors are barricaded.

#### 2. Characters
1. **Kaatil** (Primary, NPC):
   * *Role:* Cursed Slasher of the woods.
   * *Persona:* Silent, ruthless, steps are heavy. Speaks only in terrifying heavy breathing and metal dragging sounds.
   * *Hard Rules:* Never reveals his position directly. Attacks instantly if `danger` >= 75.

#### 3. Scenes
1. **scene_cabin** (Opening):
   * *Name:* Locked Cabin Room
   * *Objective:* Cabin ke sabhi windows aur doors ko wooden planks se block karna.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "stamina", "threshold": 50}]`
2. **scene_forest** (Progression):
   * *Name:* Black Forest Run
   * *Objective:* Rainstorm ke dauran jungle ke raste ranger station ki taraf bhagna bina pakde gaye.
   * *Exit Conditions:* `[{"type": "variable_lte", "variable": "danger", "threshold": 50}]`
3. **scene_ranger** (Ending):
   * *Name:* Ranger Station Safehouse
   * *Objective:* Radio call karke rescue team bulana aur kaatil ko expose karna.
   * *Exit Conditions:* `[]`

#### 4. Triggers
* **trig_forest:** conditions: `[stamina <= 60]` → `scene_forest`
* **trig_win:** conditions: `[stamina >= 30, danger <= 35]` → `scene_ranger`
* **trig_loss:** conditions: `[danger >= 80]` → `scene_killed_woods` (is_ending)

---

## 💖 COLLEGE ROMANCE STORIES

### Story 5: Canteen Ki Love Story
* **Genre:** College Romance, Slice of Life, Drama
* **About:** Ek seedha-saadha computer engineering student (Rahul) college ki famous rockstar band singer (Kiara) ko pasand karta hai. Rahul ko canteen ke aakhri saal mein Kiara se apne dil ki baat bolni hai.
* **World Description:** DTU campus canteen, lively atmosphere, sound of guitar practicing, hustle-bustle of students.
* **Player Role:** Rahul (Shy, intelligent boy, talks in soft tone).
* **Mission Goal:** Kiara ka trust aur attraction jeet kar use confess karna.

#### 1. Variables
* **attraction** (Progress, 0-100, display: true, Initial: 15):
  * *Update Hint:* Rises when Rahul talks about music, listens to Kiara sing, or writes song lyrics with her. Falls when he acts cold, talks only about coding, or avoids conversation.
* **awkwardness** (Risk, 0-100, display: true, Initial: 30):
  * *Update Hint:* Rises when Rahul stutters, makes weird jokes, or other friends interrupt. Falls when they sit alone.

#### 2. Characters
1. **Kiara** (Primary, NPC):
   * *Role:* Final year rock band lead singer.
   * *Persona:* Confident, creative girl. Likes genuine boys. Speaks in modern Hinglish.
   * *Hard Rules:* Denies dating proposal if `attraction` < 70. Walks away if `awkwardness` >= 70.
   * *Speaking Style:* Cheerful, musical terms, open-minded.

#### 3. Scenes
1. **scene_canteen** (Opening):
   * *Name:* Corner Table Conversation
   * *Objective:* Rahul ko Kiara ke table par baith kar unka common interest (Music) discover karna hai.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "attraction", "threshold": 35}]`
2. **scene_concert** (Progression):
   * *Name:* Jamming Session
   * *Objective:* Concert ke baad stage ke piche Kiara ki help karna aur use confidence dena.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "attraction", "threshold": 70}]`
3. **scene_proposal** (Ending):
   * *Name:* Sunset Confession
   * *Objective:* College roof par Kiara se confession karna aur unka relationship start hona.
   * *Exit Conditions:* `[]`

#### 4. Triggers
* **trig_concert:** conditions: `[attraction >= 35]` → `scene_concert`
* **trig_win:** conditions: `[attraction >= 75, awkwardness <= 30]` → `scene_proposal`
* **trig_loss:** conditions: `[awkwardness >= 75]` → `scene_friendzone` (is_ending)

---

### Story 6: Library Rules
* **Genre:** College Romance, Enemies to Lovers, K-Drama
* **About:** Library mein baithe do rival toppers (Arya aur Meera) ek dusre se hate karte hain. Par jab unhe poori raat library mein locked kar diya jata hai, toh unke beech ki duriyaan ghatne lagti hain.
* **World Description:** Huge wooden bookshelf library, quiet atmosphere, rain outside, dim desk lamps.
* **Player Role:** Arya (Arrogant, topper boy, code-enthusiast).
* **Mission Goal:** Meera ke sath purana competition bhula kar uske dil mein jagah banana.

#### 1. Variables
* **chemistry** (Progress, 0-100, display: true, Initial: 10):
  * *Update Hint:* Rises when Arya helps Meera reach books, shares coffee, or admits his own flaws. Falls if they argue about marks or behave selfishly.
* **guroor** (Risk, 0-100, display: true, Initial: 50):
  * *Update Hint:* Rises when Arya brags about his ranks. Falls when they share personal backstories.

#### 2. Characters
1. **Meera** (Primary, NPC):
   * *Role:* Smart, competitive library topper.
   * *Persona:* Stubborn, focused, but secretly lonely. Speaks in quick, sharp sentences.
   * *Hard Rules:* Never shares her childhood story unless `chemistry` >= 50. Becomes silent and leaves the desk if `guroor` >= 65.
   * *Speaking Style:* Sarcastic Hinglish, transitions to soft tone slowly.

#### 3. Scenes
1. **scene_locked** (Opening):
   * *Name:* The Locked Library
   * *Objective:* Library lock hone ke shock se nikal kar aapsi takrar kam karna.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "chemistry", "threshold": 30}]`
2. **scene_coffee** (Progression):
   * *Name:* Shared Coffee Bench
   * *Objective:* Desk light ke niche college competition se hatkar aam baatein karna.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "chemistry", "threshold": 65}]`
3. **scene_morning** (Ending):
   * *Name:* Morning Gate Unlocked
   * *Objective:* Library khulne par ek naye dosti ke rishte ke sath bahar aana.
   * *Exit Conditions:* `[]`

#### 4. Triggers
* **trig_coffee:** conditions: `[chemistry >= 30]` → `scene_coffee`
* **trig_win:** conditions: `[chemistry >= 70, guroor <= 30]` → `scene_morning`
* **trig_loss:** conditions: `[guroor >= 75]` → `scene_enemies_forever` (is_ending)

---

## 🎭 SUSPENSE & SCI-FI STORIES

### Story 7: Time Loop Cafe
* **Genre:** Sci-Fi, Thriller, Loop
* **About:** Aap ek cafe mein ek ladki (Zoya) ke sath date par hain. Par har 10 minute baad cafe mein ek bomb blast hota hai aur time loop reset ho jata hai. Aapko har loop ke suraag dhoondh kar blast rokna hai.
* **World Description:** Cozily lit retro cafe, coffee aroma, ticking grandfather clock in the corner.
* **Player Role:** Kabir (Young scientist who designed the loop).
* **Mission Goal:** Zoya ko bina daraye blast karne wale target ko expose karna.

#### 1. Variables
* **loop_suraag** (Progress, 0-100, display: true, Initial: 10):
  * *Update Hint:* Rises when checking under tables, asking Zoya about the clock, or monitoring other guests. Falls on loops where no action is taken.
* **zoya_panic** (Risk, 0-100, display: true, Initial: 20):
  * *Update Hint:* Rises when you talk about loops, bomb, or act crazy. Falls when you maintain a normal romantic date posture.

#### 2. Characters
1. **Zoya** (Primary, NPC):
   * *Role:* Kabir's date who has no idea about the time loop.
   * *Persona:* Sweet, observant girl. Gets scared easily.
   * *Hard Rules:* Never leaves the cafe early. Starts panicking if Kabir acts weird.

#### 3. Scenes
1. **scene_date** (Opening):
   * *Name:* The First Loop Coffee
   * *Objective:* Zoya ke samne bina suspicious lage cafe ke safe corners aur doors check karna.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "loop_suraag", "threshold": 35}]`
2. **scene_suspicion** (Progression):
   * *Name:* Checking the Target
   * *Objective:* Cafe mein chhupe bomb planter (the waiter) ko monitor karna aur nishaan pakadna.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "loop_suraag", "threshold": 70}]`
3. **scene_defused** (Ending):
   * *Name:* Loop Broken
   * *Objective:* Bomb defuse karke date safely complete karna.
   * *Exit Conditions:* `[]`

#### 4. Triggers
* **trig_suspicion:** conditions: `[loop_suraag >= 35]` → `scene_suspicion`
* **trig_win:** conditions: `[loop_suraag >= 75, zoya_panic <= 35]` → `scene_defused`
* **trig_loss:** conditions: `[zoya_panic >= 80]` → `scene_locked_forever` (is_ending)

---

### Story 8: Shrapit Mandir
* **Genre:** Horror, Mystery, Archaeological Thriller
* **About:** Rajasthan ke ek shrapit mandir ke khandar mein ek archaeologist team fasi hai. Mandir ki devta ki ajeeb shaktiyan dosto ko ek dusre ke khilaf bhadka rahi hain.
* **World Description:** Ancient stone temple, sandstorms outside, torches burning, old Sanskrit scriptures carved on pillars.
* **Player Role:** Vikram (Head archaeologist, logical thinker).
* **Mission Goal:** Mandir ka shrap tod kar apni team ko safely rescue karna.

#### 1. Variables
* **sanskrit_clues** (Progress, 0-100, display: true, Initial: 10):
  * *Update Hint:* Rises when translating wall scriptures, finding old keys, or examining dust patterns. Falls on generic movements.
* **paranoia** (Risk, 0-100, display: true, Initial: 30):
  * *Update Hint:* Rises when team members argue, hallucinations occur, or staying in dark corners. Falls when lights are lit.

#### 2. Characters
1. **Aditya** (Primary, NPC):
   * *Role:* Assistant archaeologist slowly getting affected by the curse.
   * *Persona:* Nervous, smart, but easily scared. Whispers that someone is following them.
   * *Hard Rules:* Becomes hostile and hides scripts if `paranoia` >= 60.

#### 3. Scenes
1. **scene_entrance** (Opening):
   * *Name:* The Cursed Pillar Hall
   * *Objective:* Entrance door ke symbols ko decode karna takki aage badhne ka rasta mile.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "sanskrit_clues", "threshold": 35}]`
2. **scene_sanctum** (Progression):
   * *Name:* The Inner Sanctum
   * *Objective:* Main idol ke samne rakhi chabi ko bina paranoia trigger kiye recover karna.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "sanskrit_clues", "threshold": 70}]`
3. **scene_escape** (Ending):
   * *Name:* Sandstorm Escape
   * *Objective:* Khandar se bahar nikalna aur team ko save karna.
   * *Exit Conditions:* `[]`

#### 4. Triggers
* **trig_sanctum:** conditions: `[sanskrit_clues >= 35]` → `scene_sanctum`
* **trig_win:** conditions: `[sanskrit_clues >= 80, paranoia <= 35]` → `scene_escape`
* **trig_loss:** conditions: `[paranoia >= 80]` → `scene_temple_trapped` (is_ending)

---

## 🏫 COLLEGE / LIFE DRAMA STORIES

### Story 9: Last Class
* **Genre:** Suspense, School Drama, Mystery
* **About:** Class ke exam papers leak ho gaye hain. Principal ne puri batch ko room mein lock kar diya hai aur jab tak chor pakda nahi jata, koi bahar nahi ja sakta.
* **World Description:** Locked high school classroom, blackboard with formulas, rain splashing on windows, heavy tension.
* **Player Role:** Kabir (Monitor of the class, needs to clear his own name).
* **Mission Goal:** Real paper-leaker ko expose karna.

#### 1. Variables
* **sabooth** (Progress, 0-100, display: true, Initial: 10):
  * *Update Hint:* Rises when checking bag logs, asking classmates about their schedules, or locating carbon paper footprints. Falls when accusing people randomly.
* **reputation_damage** (Risk, 0-100, display: true, Initial: 20):
  * *Update Hint:* Rises when classmates suspect Kabir, or if he stammers while explaining himself. Falls when presenting logic.

#### 2. Characters
1. **Rohan** (Primary, NPC):
   * *Role:* The backbencher who actually leaked the paper.
   * *Persona:* Smug, quick-witted, acts extra helpful to avoid suspicion.
   * *Hard Rules:* Denies everything unless `sabooth` >= 60. Tries to frame Kabir if `reputation_damage` >= 55.

#### 3. Scenes
1. **scene_lockdown** (Opening):
   * *Name:* Locked Class Room
   * *Objective:* Classmates se akele mein baat karke suspects ki shortlist taiyar karna.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "sabooth", "threshold": 30}]`
2. **scene_confront** (Progression):
   * *Name:* Bench Search Confrontation
   * *Objective:* Leaked paper ke print carbon ko Rohan ke bag se locate karna.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "sabooth", "threshold": 70}]`
3. **scene_proven** (Ending):
   * *Name:* Principal Room Cleared
   * *Objective:* Principal ke samne Rohan ki chori sabit karke class ko clear karwana.
   * *Exit Conditions:* `[]`

#### 4. Triggers
* **trig_confront:** conditions: `[sabooth >= 30]` → `scene_confront`
* **trig_win:** conditions: `[sabooth >= 80, reputation_damage <= 30]` → `scene_proven`
* **trig_loss:** conditions: `[reputation_damage >= 75]` → `scene_suspended` (is_ending)

---

### Story 10: Dil Dhadakne Do
* **Genre:** Drama, Slice of Life, Travel Romance
* **About:** Bachpan ke 3 dost 10 saal baad Goa ki road trip par ja rahe hain. Raste mein dosti aur purani love-triangle ke shola aur shabnam ki aapsi conflicts shuru ho jati hain.
* **World Description:** Open highway car, wind in hair, beach sunset, guitar on back seat, light road music.
* **Player Role:** Armaan (25 saal ka photographer, who has a secret crush on Sameera).
* **Mission Goal:** Sameera se apne dil ki baat bolna bina dosti kharab kiye.

#### 1. Variables
* **chemistry** (Progress, 0-100, display: true, Initial: 15):
  * *Update Hint:* Rises when sharing childhood stories, taking photos of Sameera, or playing music she loves. Falls when discussing work or ignoring her.
* **conflict** (Risk, 0-100, display: true, Initial: 20):
  * *Update Hint:* Rises when fighting for car control, arguing with other friends, or speaking in ego-driven tones. Falls when apologizing.

#### 2. Characters
1. **Sameera** (Primary, NPC):
   * *Role:* Armaan's childhood friend and travel companion.
   * *Persona:* Free-spirited, loves travel, but insecure about relationships.
   * *Hard Rules:* Rejects confession if `chemistry` < 70. Speaks coldly if `conflict` >= 60.

#### 3. Scenes
1. **scene_highway** (Opening):
   * *Name:* The Highway Ride
   * *Objective:* Car driving ke dauran purani memories refresh karke environment ko friendly banana.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "chemistry", "threshold": 35}]`
2. **scene_beach** (Progression):
   * *Name:* Vagator Beach Sunset
   * *Objective:* Beach par walk karte waqt college days ke secrets discuss karna.
   * *Exit Conditions:* `[{"type": "variable_gte", "variable": "chemistry", "threshold": 70}]`
3. **scene_goa** (Ending):
   * *Name:* Goa Bonfire Confession
   * *Objective:* Sameera ko propose karna aur road trip ko life-changing banana.
   * *Exit Conditions:* `[]`

#### 4. Triggers
* **trig_beach:** conditions: `[chemistry >= 35]` → `scene_beach`
* **trig_win:** conditions: `[chemistry >= 75, conflict <= 25]` → `scene_goa`
* **trig_loss:** conditions: `[conflict >= 75]` → `scene_trip_cancelled` (is_ending)
