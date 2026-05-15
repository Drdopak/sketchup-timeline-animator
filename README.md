# Timeline Animator (SketchUp Plugin)

## Описание проекта (Project Context)
**Timeline Animator** — это современный плагин для SketchUp, цель которого — заменить неудобный встроенный инструмент динамических компонентов. 
Плагин предоставляет интерфейс на базе таймлайна и ключевых кадров (keyframes), схожий с профессиональными видеоредакторами (например, DaVinci Resolve или After Effects). 
Пользователь может выбирать компоненты, перемещать их во времени и сохранять позиции/вращения, чтобы затем проигрывать плавную анимацию (интерполяцию).

## Стек технологий
* **Backend:** SketchUp Ruby API (Ruby)
* **Frontend:** React, TypeScript, Vite
* **Интеграция:** `UI::HtmlDialog` (Используется для рендеринга React-приложения внутри SketchUp и организации двустороннего моста обмена данными).

## Структура папок (Architecture)
Код разрабатывается в произвольной папке (например, `IT Projects/Sketchup Plugin`) и подключен к SketchUp через **симлинки** в `AppData/Roaming/SketchUp/SketchUp 202X/SketchUp/Plugins`.

```text
Sketchup Plugin/
├── Drdopak_timeline_animator.rb         # Корневой файл регистрации расширения (SketchupExtension)
├── README.md                            # Этот файл (Контекст для AI)
└── Drdopak_timeline_animator/           # Основная папка плагина
    ├── main.rb                          # Точка входа Ruby. Создает UI::HtmlDialog, мост и Observer'ы
    ├── ui/                              # СКОМПИЛИРОВАННЫЙ frontend (Сюда Vite сохраняет index.html и JS/CSS)
    └── frontend/                        # ИСХОДНИКИ React (Vite проект)
        ├── vite.config.ts               # Настроен на сборку в ../ui с base: './'
        ├── src/
        │   ├── App.tsx                  # Главный компонент (Ловит данные из Ruby, рисует UI)
        │   └── App.css                  # Стили интерфейса (Тёмная тема)
        └── package.json
```

## Текущий статус разработки (Current State)
**Реализовано ядро плагина:**
1. Настроено окно `UI::HtmlDialog` и мост с React.
2. **Ruby -> React:** Написан `SelectionObserver` (`main.rb`). При клике на компонент отправляется дерево слоев: `window.receiveSketchUpData(json)`.
3. **React UI:** Сверстана левая панель слоев и правая панель с таймлайном, дорожками и ползунком времени (Playhead).
4. **Ключевые кадры:** При нажатии "Добавить ключ" в UI, Ruby считывает матрицу `Transformation` выделенных объектов и сохраняет её в Attribute Dictionary (`Drdopak_Timeline`) файла `.skp`. React считывает это и рисует ромбики.
5. **Анимация (Интерполяция):** При перетягивании ползунка React постоянно вызывает `seek_frame(frame)`. Ruby на лету высчитывает промежуточную позицию между ближайшими ключами с помощью `Geom::Transformation.interpolate` и двигает компоненты во вьюпорте.

## Руководство разработчика (Dev Workflow)

### 1. Как вносить изменения во Frontend
Все исходники интерфейса лежат в папке `frontend/`. 
После внесения изменений необходимо пересобрать проект, чтобы Ruby подхватил новые файлы:
```bash
cd Drdopak_timeline_animator/frontend
npm run build
```
*(Это обновит папку `ui/`, откуда SketchUp читает HTML).*

### 2. Как обновлять Ruby-код без перезапуска SketchUp
Если внесены изменения в файл `main.rb`, не нужно перезапускать SketchUp. Достаточно выполнить в Ruby-консоли внутри SketchUp:
```ruby
load "Drdopak_timeline_animator/main.rb"
```

## Следующие шаги (Next Steps - Идеи для развития)
1. Сделать кнопку **Play/Pause** во Frontend для автоматического проигрывания таймлайна.
2. Добавить возможность **удалять ключи** (кликом по ромбику).
3. Сохранение количества кадров и FPS в настройки сцены SketchUp.
