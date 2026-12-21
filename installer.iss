#define MyAppName "Строфы"
#define MyAppVersion "1.3.1"
#define MyAppPublisher "Strofy"
#define MyAppExeName "Strofy.exe"

[Setup]
AppId={{1162C44B-C3FD-4942-B562-F151D5403C40}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppComments=Песни с holychords.pro в чистый текст для Holyrics
VersionInfoVersion={#MyAppVersion}

OutputDir=installer
OutputBaseFilename=Strofy-Setup-{#MyAppVersion}

; Установка для текущего пользователя без прав администратора
DefaultDirName={localappdata}\Programs\{#MyAppName}
DefaultGroupName={#MyAppName}

; Разрешаем выбрать папку установки
DisableDirPage=no

; Показываем выбор папки меню Пуск
DisableProgramGroupPage=no

; НЕ требуем права администратора
PrivilegesRequired=lowest

; Не создавать запрос UAC
PrivilegesRequiredOverridesAllowed=commandline

; Информация об установленном приложении
UninstallDisplayName={#MyAppName}
UninstallDisplayIcon={app}\{#MyAppExeName}

; Иконка установщика и мастера
SetupIconFile=windows\runner\resources\app_icon.ico

; Современный интерфейс
WizardStyle=modern

; Создаём деинсталлятор
Uninstallable=yes

; Не добавлять приложение в автозапуск
DisableStartupPrompt=yes

; x64 Flutter application
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

; Закрыть запущенное приложение перед обновлением файлов
CloseApplications=yes
RestartApplications=no

; Сжатие (lzma2, максимальное)
Compression=lzma2/max
SolidCompression=yes

; Русский интерфейс установщика
[Languages]
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

; Выбор ярлыков
[Tasks]
Name: "desktopicon"; \
    Description: "Создать ярлык на рабочем столе"; \
    GroupDescription: "Дополнительные ярлыки:"; \
    Flags: unchecked

Name: "startmenuicon"; \
    Description: "Создать ярлык в меню Пуск"; \
    GroupDescription: "Дополнительные ярлыки:"; \
    Flags: checkedonce

; Файлы Flutter-приложения
[Files]
Source: "installer-staging\*"; \
    DestDir: "{app}"; \
    Flags: recursesubdirs createallsubdirs ignoreversion

; Ярлыки
[Icons]

; Рабочий стол — по выбору пользователя
Name: "{autodesktop}\{#MyAppName}"; \
    Filename: "{app}\{#MyAppExeName}"; \
    WorkingDir: "{app}"; \
    Tasks: desktopicon

; Меню Пуск — по выбору пользователя
Name: "{group}\{#MyAppName}"; \
    Filename: "{app}\{#MyAppExeName}"; \
    WorkingDir: "{app}"; \
    Tasks: startmenuicon

; Удаление — всегда доступно в меню Пуск
Name: "{group}\Удалить {#MyAppName}"; \
    Filename: "{uninstallexe}"

; Запуск после установки
[Run]
Filename: "{app}\{#MyAppExeName}"; \
    Description: "Запустить {#MyAppName}"; \
    Flags: nowait postinstall skipifsilent

; Тихое обновление запускает приложение после завершения установки.
Filename: "{app}\{#MyAppExeName}"; \
    Check: WizardSilent; \
    Flags: nowait
