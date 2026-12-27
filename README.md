# Launchpad Cue Bridge

[Русский](#русский) · [English](#english)

## Русский

Приложение для строки меню macOS, которое превращает Novation Launchpad Mini
MK3 в панель управления двумя деками rekordbox или Serato DJ Pro.
Раскладки, слои и назначения можно редактировать перетаскиванием.
Для каждого DJ-приложения сохраняется своя раскладка.

### Что понадобится

- macOS 13 или новее и Xcode или Command Line Tools со Swift 5.9 или новее для сборки.
- Novation Launchpad Mini MK3 по USB.
- rekordbox 7 в режиме **Performance** с доступом к **MIDI Learn**. Проверено
  на rekordbox 7.3.0 с подключённым DDJ‑FLX4 в качестве Hardware Unlock.
  [Список устройств Hardware Unlock](https://rekordbox.com/en/support/faq/v7/#faq-q700001)

### Сборка и подключение

Из каталога проекта запусти сборку и открой приложение.

```sh
zsh build.sh
open "build/Launchpad Cue Bridge.app"
```

1. Подключи Launchpad и DDJ‑FLX4, если используешь его для Hardware Unlock.
   После запуска приложения в строке меню появится **CUE**. Мост сам
   переведёт Launchpad в **Programmer Mode**.
2. В rekordbox открой **Performance → MIDI**. В списке **Connected
   device** выбери **Launchpad Cue Bridge**.
3. Нажми **IMPORT** и выбери MIDI-профиль из корня проекта.
   [Launchpad Cue Bridge.midi.csv](Launchpad%20Cue%20Bridge.midi.csv)
4. Загрузи по треку в деки 1 и 2. Чтобы использовать стемы, включи
   **Preferences → Extensions → STEMS → Enable the STEMS Function** и
   выбери режим **3 Stems (VOCAL, INST, DRUMS)**.
   [Документация rekordbox по STEMS](https://rekordbox.com/en/support/faq/stems-7/)

### Serato DJ Pro

Поддержка Serato пока экспериментальная. Режим использует отдельный
MIDI-порт и отдельную раскладку. Для DDJ-FLX4 нужен активированный Serato DJ Pro.
[Условия Serato для DDJ-FLX4](https://serato.com/dj/hardware/pioneer-ddj-flx4)

1. В меню **CUE → DJ** выбери **Serato DJ Pro**.
2. Нажми **CUE → Установить MIDI-пресет Serato…**.
3. В **Serato → Setup → MIDI** выбери **Launchpad Cue Bridge Serato**,
   включи **Enable MIDI Device**, затем выбери одноимённый пресет и нажми
   **Load**. После загрузки включи **Enable Output Lighting**.
   [Настройки MIDI Serato](https://support.serato.com/hc/en-us/articles/223446808-MIDI)

В стандартной раскладке два блока по восемь Hot Cue занимают первые два
ряда. Нижняя правая круглая кнопка работает как модификатор удаления,
как и в rekordbox. В каталоге есть стемы, Stem FX, тональность и
транспорт, ручные петли и Loop Roll, размеры Auto Loop и Beat Jump,
навигация по библиотеке, банки и маршрутизация FX, а также банки,
запуск и остановка сэмплов. Для сдвига
тональности нужен **Pitch ’n Time DJ**.
[О тональности в Serato](https://support.serato.com/hc/en-us/articles/207748178-Key-Shift-and-Key-Sync-with-Pitch-n-Time-DJ)

Launchpad показывает сохранённые цвета Hot Cue из тегов локальных файлов
FLAC, MP3, AIFF и WAV, если в журнале Serato есть запись о загрузке файла
в деку. В меню **CUE** указаны деки, для которых мост прочитал цвета.
При отсутствии цвета, в том числе у стриминговых треков, занятый слот
светится белым. Включи **Enable Output Lighting**, чтобы мост получал
изменения занятости слотов по MIDI.

### Раскладка по умолчанию в rekordbox

```text
Дека 1       Дека 2
A B C D      A B C D
E F G H      E F G H
I J K L      I J K L
M N O P      M N O P
V I D +      V I D +     Стемы / тональность +1
V I D −      V I D −     Stem FX / тональность −1
· · · ·      · · · ·
· · · ·      · · · ·
```

| Пэды | Действие |
| --- | --- |
| **A–P** | Яркий пэд вызывает Hot Cue. Тусклый ставит точку в текущей позиции трека. |
| **Красная круглая кнопка внизу правого края + A–P** | Удерживай красную кнопку и нажми пэд, чтобы удалить его Hot Cue. |
| **V / I / D, ряд 5** | Управляют вокалом (зелёный), инструментами (красный) и ударными (синий) своей деки в режиме **Mute** или **Solo**, выбранном в rekordbox. |
| **V / I / D, ряд 6** | Выбирают, на какие стемы подаются эффекты. Эта настройка общая в rekordbox, поэтому обе группы FX показывают одно и то же состояние. |
| **+ / −** | Меняют тональность своей деки на один полутон. Янтарный повышает, фиолетовый понижает. |

Включённые пэды стемов и Stem FX горят постоянно, выключенные мигают.
Пока состояние ещё не пришло от rekordbox, пэд приглушён.

### Своя раскладка

Открой **CUE → Настроить раскладку…**. Выбери вкладку в каталоге и перетащи
действие на квадратный пэд или круглую кнопку. Можно также нажать пэд, затем
действие в каталоге. Чтобы переместить существующее назначение, перетащи его
на другую кнопку. Если она занята, назначения поменяются местами.
**Убрать действие** освобождает кнопку и гасит её подсветку.

В списке слоёв можно создать новый слой, скопировать, переименовать или
удалить существующий. По умолчанию круглые **◀ / ▶** сверху переключают
слои. Можно назначить переход к конкретному слою на любую кнопку или
выбрать слой в меню **CUE**. **Применить** сохраняет изменения и обновляет
Launchpad. **Стандартная раскладка** восстанавливает назначения редактируемого
слоя. Прежняя пользовательская раскладка переносится в слой **Основной**.

В расширенном MIDI-профиле есть ещё 104 назначения для воспроизведения,
петель, переходов, библиотеки, эффектов и сэмплера. Если ты уже
пользовался мостом, заново импортируй CSV из корня проекта в порт
**Launchpad Cue Bridge**, чтобы активировать новые команды. Если ты
менял профиль в rekordbox вручную, сначала сохрани его копию через
**MIDI → EXPORT**.

На вкладке **MIDI** есть **Своё MIDI-действие…** для других команд.
Задай название и свободный код канала 16, например `9F01` для Note или
`BF01` для CC. Примени раскладку, затем в **MIDI** на порту моста добавь
нужную функцию (**ADD**) и привяжи кнопку через **LEARN**.
[Руководство rekordbox по MIDI Learn](https://cdn.rekordbox.com/files/20241203210623/rekordbox7.0.5_midi_learn_operation_guide_EN.pdf)

### Цвета Hot Cue из rekordbox

Установи uv, затем создай окружение и добавь зависимость для чтения цветов.
[Установка uv](https://docs.astral.sh/uv/getting-started/installation/)

```sh
support="$HOME/Library/Application Support/Launchpad Cue Bridge"
uv venv --python 3.13 --allow-existing "$support/venv"
uv pip install --python "$support/venv/bin/python" pyrekordbox==0.5.0
```

В меню **CUE** нажми **Enable Accessibility…** и разреши доступ для
**Launchpad Cue Bridge** в **Системные настройки → Конфиденциальность
и безопасность → Универсальный доступ**. Мост считывает названия треков
и времена точек в деках, чтобы сопоставить их с цветами в локальной
библиотеке rekordbox. Библиотека открывается только для чтения.
[Настройка разрешения в macOS](https://support.apple.com/guide/mac-help/mh43185/mac)

Если цвет пока недоступен, занятый Hot Cue светится белым. Включённый по
умолчанию пункт **CUE → Насыщенные цвета** усиливает подсветку, сохраняя
оттенок. Выключи его, чтобы передавать исходные RGB-значения.

### Если что-то не работает

- **Кнопки MIDI нет.** Проверь режим **Performance** и доступ к MIDI Learn.
  В связке с Hardware Unlock Mac должен видеть DDJ‑FLX4 по USB.
- **В MIDI нет порта моста.** Запусти **Launchpad Cue Bridge**, затем открой
  окно MIDI заново. Если трек уже был загружен, перезагрузи его в деке,
  чтобы обновить состояние пэдов.
- **Занятые Hot Cue в rekordbox белые.** Проверь Python-окружение и доступ
  **«Универсальный доступ»**. После пересборки macOS может попросить
  подтвердить разрешение снова.
- **Нужно выйти из Programmer Mode.** Выбери **CUE → Quit Launchpad Cue
  Bridge** и переподключи Launchpad по USB.

---

## English

A macOS menu bar app that turns a Novation Launchpad Mini MK3 into a
two-deck controller for rekordbox or Serato DJ Pro. Edit assignments
and layers with drag-and-drop. Each DJ application has its own layout.

### Requirements

- macOS 13 or later and Xcode or Command Line Tools with Swift 5.9 or later for the build.
- A Novation Launchpad Mini MK3 connected over USB.
- rekordbox 7 in **Performance** mode with **MIDI Learn** available.
  Tested with rekordbox 7.3.0 and a connected DDJ‑FLX4 for Hardware Unlock.
  [Hardware Unlock devices](https://rekordbox.com/en/support/faq/v7/#faq-q700001)

### Build and connect

Build and open the app from the project directory.

```sh
zsh build.sh
open "build/Launchpad Cue Bridge.app"
```

1. Connect the Launchpad and the DDJ‑FLX4 if you use it for Hardware Unlock.
   Launching the app adds **CUE** to the menu bar. The bridge puts the
   Launchpad in **Programmer Mode** automatically.
2. In rekordbox, open **Performance → MIDI**. Select **Launchpad Cue Bridge**
   under **Connected device**.
3. Click **IMPORT** and select the MIDI profile from the project root.
   [Launchpad Cue Bridge.midi.csv](Launchpad%20Cue%20Bridge.midi.csv)
4. Load a track into each of decks 1 and 2. To use stems, turn on
   **Preferences → Extensions → STEMS → Enable the STEMS Function** and
   select **3 Stems (VOCAL, INST, DRUMS)**.
   [rekordbox STEMS documentation](https://rekordbox.com/en/support/faq/stems-7/)

### Serato DJ Pro

Serato support is experimental. It uses a separate virtual MIDI port and
layout. The DDJ-FLX4 requires an activated copy of Serato DJ Pro.
[Serato licensing for the DDJ-FLX4](https://serato.com/dj/hardware/pioneer-ddj-flx4)

1. Select **Serato DJ Pro** in **CUE → DJ**.
2. Select **CUE → Установить MIDI-пресет Serato…** (Install Serato preset).
3. In **Serato → Setup → MIDI**, select **Launchpad Cue Bridge Serato**,
   turn on **Enable MIDI Device**, select the matching preset and click
   **Load**. Turn on **Enable Output Lighting** after loading the preset.
   [Serato MIDI settings](https://support.serato.com/hc/en-us/articles/223446808-MIDI)

The default layout places eight Hot Cues per deck in the first two rows.
Hold the bottom-right round button and press a cue pad to delete that cue.
The Serato catalog includes stems, Stem FX, key and transport controls,
manual loops and Loop Roll, Auto Loop and Beat Jump lengths, browser
navigation, FX banks and routing, and sampler banks, playback and stop.
Key shifting requires **Pitch ’n
Time DJ**. [Serato key controls](https://support.serato.com/hc/en-us/articles/207748178-Key-Shift-and-Key-Sync-with-Pitch-n-Time-DJ)

Launchpad shows saved Hot Cue colors from local FLAC, MP3, AIFF and WAV
tags when Serato's log identifies the file on the deck. The **CUE** menu
lists the decks whose colors the bridge has read. When a color is
unavailable, including for streaming tracks, an occupied pad is white.
Turn on **Enable Output Lighting** to receive slot status changes over MIDI.

### Default rekordbox layout

```text
Deck 1       Deck 2
A B C D      A B C D
E F G H      E F G H
I J K L      I J K L
M N O P      M N O P
V I D +      V I D +     Stems / semitone up
V I D −      V I D −     Stem FX / semitone down
· · · ·      · · · ·
· · · ·      · · · ·
```

| Pads | Action |
| --- | --- |
| **A–P** | A bright pad triggers a Hot Cue. A dim pad sets one at the current playhead position. |
| **Red round button at the bottom of the right edge + A–P** | Hold the red button and press a cue pad to delete that Hot Cue. |
| **V / I / D, row 5** | Control Vocal (green), Inst (red) and Drums (blue) on that deck, using the **Mute** or **Solo** setting in rekordbox. |
| **V / I / D, row 6** | Select which stems receive effects. rekordbox applies this selection globally, so both FX groups show the same state. |
| **+ / −** | Shift that deck's key by one semitone. Amber shifts up and purple shifts down. |

Enabled stem and Stem FX pads are solid. Disabled pads blink. A pad stays
dim until the bridge receives its first state from rekordbox.

### Customize the layout

Open **CUE → Настроить раскладку…** (Edit layout). Select a catalog tab
and drag an action to a square pad or a round button. You can also click a
pad and then click an action. Drag an existing assignment to another button
to move it. If that button is occupied, the assignments swap.
**Убрать действие** (Remove action) clears the button and turns off its LED.

Use the layer list to create, copy, rename or delete layers. The round
**◀ / ▶** buttons at the top switch layers by default. You can also assign
a specific layer to any button or select one from the **CUE** menu.
**Применить** (Apply) saves your changes and updates the Launchpad.
**Стандартная раскладка** (Default layout) restores the selected layer's
default assignments. An existing custom layout is carried into the
**Основной** (Main) layer.

The extended MIDI profile supplies 104 additional assignments for playback,
loops, jumps, browsing, effects and the sampler. If you already use the
bridge, reimport the repository's CSV for the **Launchpad Cue Bridge** port
to enable the new actions. If you customized the mapping in rekordbox,
save a copy via **MIDI → EXPORT** first.

To map another command, choose **Своё MIDI-действие…** (Custom MIDI action) on the **MIDI** tab.
Enter a name and a free channel 16 code such as `9F01` for Note or `BF01` for
CC. Apply the layout, then open **MIDI** for the bridge port, click **ADD**
for the desired function and bind the pad with **LEARN**.
[rekordbox MIDI Learn guide](https://cdn.rekordbox.com/files/20241203210623/rekordbox7.0.5_midi_learn_operation_guide_EN.pdf)

### Hot Cue colors from rekordbox

Install uv, then create the Python environment and add the library reader.
[Install uv](https://docs.astral.sh/uv/getting-started/installation/)

```sh
support="$HOME/Library/Application Support/Launchpad Cue Bridge"
uv venv --python 3.13 --allow-existing "$support/venv"
uv pip install --python "$support/venv/bin/python" pyrekordbox==0.5.0
```

In the **CUE** menu, select **Enable Accessibility…**, then allow
**Launchpad Cue Bridge** in **System Settings → Privacy & Security →
Accessibility**. The bridge reads track titles and cue times from the
decks to match colors in the local rekordbox library. It opens the library
read-only. [Apple's Accessibility permission guide](https://support.apple.com/guide/mac-help/mh43185/mac)

An occupied cue lights up white while its color is unavailable.
**CUE → Насыщенные цвета** (Boost colors) is on by default and makes pads
more vivid while preserving the hue. Turn it off to use the original RGB
values.

### Troubleshooting

- **The MIDI button is missing.** Check **Performance** mode and MIDI Learn
  access. If you use Hardware Unlock, make sure the Mac sees the DDJ‑FLX4 over USB.
- **The bridge is missing from the MIDI device list.** Start **Launchpad Cue
  Bridge** and reopen the MIDI window. If a track was already loaded, reload
  it in its deck to refresh the pad state.
- **Occupied Hot Cues are white in rekordbox.** Check the Python environment and
  **Accessibility** permission. macOS may ask you to grant it again after a rebuild.
- **To leave Programmer Mode**, select **CUE → Quit Launchpad Cue Bridge**,
  then reconnect the Launchpad over USB.


## Разработка / Development

`swift test` запускает тесты раскладок, MIDI и подсветки без оборудования.
`swift test` runs the layout, MIDI routing and lighting tests without hardware.
[Architecture and project structure](ARCHITECTURE.md)

### Версии / Versions

В [Info.plist](Resources/Info.plist) хранятся версия приложения
(`CFBundleShortVersionString`) и номер сборки (`CFBundleVersion`).
Для новой версии обнови оба поля и отметь соответствующий коммит тегом
`vMAJOR.MINOR.PATCH`. Для новой сборки той же версии увеличь только номер
сборки. Установленную версию можно посмотреть в **CUE → О приложении…**.

[Info.plist](Resources/Info.plist) stores the app version
(`CFBundleShortVersionString`) and build number (`CFBundleVersion`).
For a new version, update both fields and tag the corresponding commit
as `vMAJOR.MINOR.PATCH`. For another build of the same version, increment
the build number. Find the installed version under **CUE → О приложении…**
(About).
