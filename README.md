# Удаление Microsoft Office для Mac

<p align="center">
  <a href="https://github.com/f0nwa/OfficeUninstall/actions/workflows/ci.yml"><img alt="CI status" src="https://img.shields.io/github/actions/workflow/status/f0nwa/OfficeUninstall/ci.yml?branch=master&label=CI&logo=github&style=flat"></a>
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-007ec6?style=flat"></a>
  <img alt="Platform: macOS" src="https://img.shields.io/badge/platform-macOS-000000?style=flat">
  <img alt="Shell: POSIX sh" src="https://img.shields.io/badge/shell-POSIX%20sh-4c1?logo=gnometerminal&logoColor=white&style=flat">
  <a href="https://www.shellcheck.net/"><img alt="Linted with ShellCheck" src="https://img.shields.io/badge/linted-shellcheck-dfb317?style=flat"></a>
</p>

Интерактивный shell-скрипт, который полностью удаляет Microsoft Office для Mac 2021/2024/365. Перед удалением он может сохранить данные Outlook, а второй скрипт вернёт их в новую установку.

Скрипты проверены на Office 2021, 2024 и 365. Пути более старых версий (2011, 2016, 2019) в скрипт тоже заложены, но на этих версиях работа не проверялась.

**Не знаете, с чего начать? [Пошаговая инструкция: переустановить Office начисто](docs/userguide/reinstall-office.md).**

[Использование](#использование) · [Восстановление Outlook](#восстановление-профиля-outlook) · [Отключение MAU](#отключение-microsoft-autoupdate) · [Где скачать и как активировать](#где-скачать-office-и-как-активировать) · [Другие решения](#другие-решения) · [English](#english)

## Что делает

- Перед вопросами проверяет, что реально осталось: системные файлы, профиль, данные Outlook, чеки установки, связку ключей, иконки Dock.
- Предлагает автоматические сценарии с одним подтверждением и выборочное удаление. После автоматической очистки повторяет проверку.
- Вариант с сохранением почты сверяет копию Outlook с оригиналом до удаления.
- OneDrive и Defender можно удалить по отдельности в выборочном режиме.
- Пароли не читает. Для автоматической очистки использует только однозначно определённые записи Office Identities и OneAuthAccount.
- Язык интерфейса выбирается по языку macOS: русский или английский.

## Использование

Скрипт запускается сразу по сети, скачивать его и указывать параметры не нужно. Закройте все приложения Office и выполните в Terminal:

```
sh -c "$(curl -fsSL https://raw.githubusercontent.com/f0nwa/OfficeUninstall/master/office_uninstaller.sh)"
```

В начале скрипт предупредит, что сейчас потребуется локальный пароль от вашей учётной записи macOS (при вводе символы не отображаются), и сам запросит права администратора. Запуск с `sudo sh -c "…"` тоже работает, а `sudo su` **не нужен**: скрипт сам определяет настоящего пользователя.

Скрипт покажет меню. Введите номер пункта. После выполнения сценария нажмите **Enter**, чтобы вернуться в меню, или **0**, чтобы выйти. В главном меню обе клавиши завершают работу. При запуске с параметром скрипт выполняет один сценарий и завершается. Для запуска из папки проекта используйте `sh office_uninstaller.sh`. Можно сразу добавить параметр из таблицы.

| Пункт | Сценарий | Параметр |
|---|---|---|
| 1 | Проверить установку без изменений | `--scan` |
| 2 | Сбросить лицензии и вход, сохранить приложения и почту | `--reset` |
| 3 | Скопировать Outlook на Рабочий стол, проверить копию и удалить Office с локальным профилем | `--keep-mail` |
| 4 | Удалить Office и **безвозвратно удалить локальную почту без копии** | `--clean` |
| 5 | Выбрать отдельные компоненты, включая OneDrive и Defender, подтвердить каждую запись связки ключей | `--uninstall` |
| 6 | Выбрать резервную копию и восстановить лицензии без перезаписи новых | `--restore-licenses ПУТЬ` |

**Пункты 2–4** показывают план и запрашивают одно подтверждение. По умолчанию ответ «нет». macOS может отдельно запросить разрешения. Для пунктов 3 и 4 потребуется полный доступ к диску. Оба удаляют Microsoft AutoUpdate. При ошибке проверки копии в пункте 3 удаление отменяется.

Лицензии переносятся в резервную папку для всего Mac. Скрипт удаляет подходящие записи входа всех учётных записей текущего профиля и переносит связанные файлы OneAuth. Возможен выход из других приложений Microsoft. OneDrive и Defender остаются установленными. Пункт 6 восстанавливает только лицензии.

Для [перехода на LTSC без переустановки](docs/userguide/reinstall-office.md#переход-на-office-ltsc-standard-2024-без-переустановки) используйте пункт 2. Если нужно сохранить вход, запустите `sh office_uninstaller.sh --reset-licenses`. Для выборочного сброса входа без изменения лицензий есть `--reset-auth`.

После удаления рекомендуется перезагрузить компьютер, особенно перед повторной установкой Office; в остальных случаях это необязательно.

Интерфейс цветной, при долгих операциях показывается анимация. Цвета отключаются переменной `NO_COLOR=1` или если вывод не в терминал.

## Восстановление профиля Outlook

Если вы согласились на копию данных Outlook, она лежит на Рабочем столе в папке `OfficeUninstall-backup-ГГГГММДД-ЧЧММСС`. Установите Office, закройте все приложения Office и выполните в Terminal (пароль не нужен, `sudo` не используйте):

```
sh -c "$(curl -fsSL https://raw.githubusercontent.com/f0nwa/OfficeUninstall/master/office_restore.sh)"
```

Что делает скрипт:

1. Проверяет «Полный доступ к диску» для Terminal и при необходимости просит его выдать.
2. Проверяет, что Outlook установлен, а приложения Office закрыты.
3. Находит на Рабочем столе папку `OfficeUninstall-backup-*`. Если их несколько, предложит выбрать; свою папку можно передать аргументом. О неполной копии предупредит.
4. Если контейнеры ещё не созданы, сам запустит Outlook, чтобы macOS их создала, и сам его закроет.
5. Сохраняет текущие данные Outlook на Рабочий стол в `OfficeUninstall-before-restore-*`, копирует данные из резервной копии и проверяет число файлов.

После работы скрипт подскажет отключить «Полный доступ к диску», если он выдавался во время запуска.

Что важно знать:

- Почта IMAP, Exchange и Microsoft 365 подтянется с сервера, но после восстановления может понадобиться войти в аккаунт заново.
- Восстанавливайте копию в ту же или более новую версию Outlook: более старая может не открыть базу.
- Не удаляйте папку с копией, пока не убедитесь, что всё на месте.

<details>
<summary>То же самое вручную</summary>

Папки внутри копии повторяют исходные места, поэтому их нужно вернуть обратно:

| Папка в копии | Куда положить |
|---|---|
| `com.microsoft.Outlook` | `~/Library/Containers/` |
| `UBF8T346G9.Office` | `~/Library/Group Containers/` |

1. Установите Office и один раз запустите Outlook, чтобы macOS создала контейнеры с правильными правами. Затем полностью закройте Outlook (Cmd+Q).
2. В Finder нажмите Cmd+Shift+G и откройте `~/Library/Containers`. Перенесите туда `com.microsoft.Outlook` из копии и согласитесь на замену. Так же замените `UBF8T346G9.Office` в `~/Library/Group Containers`.
3. Запустите Outlook: профиль и локальные данные должны вернуться.

Если Finder не даёт заменить папки (контейнеры защищены macOS), используйте Terminal. Подставьте имя своей папки с копией:

```
cd ~/Desktop/OfficeUninstall-backup-ГГГГММДД-ЧЧММСС
osascript -e 'quit app "Microsoft Outlook"'
rsync -a com.microsoft.Outlook/ ~/Library/Containers/com.microsoft.Outlook/
rsync -a UBF8T346G9.Office/ "$HOME/Library/Group Containers/UBF8T346G9.Office/"
```

Terminal может потребовать «Полный доступ к диску» (Системные настройки → Конфиденциальность и безопасность).

</details>

## Отключение Microsoft AutoUpdate

Office обновляется через Microsoft AutoUpdate (MAU): отдельное приложение с фоновыми службами, которое после установки само проверяет обновления. Если оно не нужно, его можно удалить, не трогая сам Office. Основной скрипт удаляет MAU вместе со всем Office, а этот нужен, когда Office уже установлен заново.

Закройте окна MAU, если они открыты, и выполните в Terminal:

```
sh -c "$(curl -fsSL https://raw.githubusercontent.com/f0nwa/OfficeUninstall/master/office_remove_mau.sh)"
```

Скрипт предупредит про пароль учётной записи macOS и сам запросит права администратора (`sudo su` не нужен). Затем он проверит, что осталось от MAU, и спросит подтверждение (по умолчанию «нет»). Если согласиться, он остановит фоновые службы и удалит:

- `/Library/Application Support/Microsoft/MAU2.0` (приложение Microsoft AutoUpdate и Update Assistant);
- `/Library/LaunchAgents/com.microsoft.update.agent.plist`;
- `/Library/LaunchDaemons/com.microsoft.autoupdate.helper.plist`;
- `/Library/PrivilegedHelperTools/com.microsoft.autoupdate.helper`.

Что важно знать:

- После удаления пункт «Проверить обновления» в Office перестанет работать: обновления придётся ставить вручную, скачав установщик с сайта Microsoft.
- Переустановка или обновление Office может вернуть MAU: тогда запустите скрипт ещё раз.
- Если MAU уже нет, скрипт сообщит об этом и ничего не изменит.

## Где скачать Office и как активировать

**Где скачать.** Актуальные установщики Microsoft публикует на странице [Update history for Office for Mac](https://learn.microsoft.com/en-us/officeupdates/update-history-office-for-mac). Там есть пакет установки всего набора Office (с Microsoft Teams и без него) для новой установки и пакеты обновления отдельных приложений (Word, Excel, PowerPoint, Outlook, OneNote). Ссылки на скачивание даны только для последних выпусков, поддерживается только самая новая версия. Отдельных установщиков для каждого приложения на странице нет.

**Как активировать.** Активировать Office нужно до работы с Outlook: без активации почтовым ящиком воспользоваться не получится.

- **Microsoft 365 (подписка).** Запустите любое приложение Office и войдите в учётную запись с активной подпиской.
- **Office LTSC 2024 и 2021 для Mac по корпоративной лицензии.** Активирует Volume License (VL) Serializer: пакет `.pkg`, который запускают на Mac с установленным Office. Скачать его может только администратор корпоративного лицензирования: [Microsoft 365 admin center](https://admin.microsoft.com/) → Billing → Your products → Volume licensing → вкладка Download and keys, поиск «Office LTSC Standard for Mac 2024» или «2021». Подробности в [документации Microsoft](https://learn.microsoft.com/en-us/microsoft-365-apps/mac/volume-license-serializer). Скрипт проверяет файлы лицензий в `/Library/Preferences/` и каталоги `/Library/Microsoft/Office/Licenses/*/Perpetual/`.

После переноса лицензий в резервную папку снова запустите VL Serializer для активации Office LTSC. Для подписки Microsoft 365 достаточно снова войти в учётную запись.

## Другие решения

Ниже инструменты, которые я проверил на момент написания (октябрь 2026). Отдельного официального «удалителя» Office для Mac я не нашёл: у Microsoft есть только инструкция по ручному удалению и инструмент удаления лицензий.

| Решение | Что делает | Актуальность | Когда выбрать |
|---|---|---|---|
| [Инструкция Microsoft по полному удалению](https://support.microsoft.com/en-us/office/troubleshoot-office-for-mac-issues-by-completely-uninstalling-before-you-reinstall-ec3aa66e-6a76-451f-9d35-cba2e14e94c0) | Ручное удаление приложений, системных файлов и папок в `~/Library` через Finder | Официальная, обновляется Microsoft | Когда нужно сверить, что удаляется, или выполнить шаги вручную |
| [Инструмент удаления лицензий Microsoft](https://support.microsoft.com/en-us/microsoft-365-activation-licensing/how-to-remove-office-license-files-on-a-mac) | Только лицензии (Microsoft 365, Office 2024 и 2021 для Mac), приложения не удаляет | Официальный, актуальный. По опыту автора проекта, на некоторых сборках не снимал лицензию Microsoft 365: тогда помогает выйти из аккаунта в приложениях Office и удалить записи Office в связке ключей перед запуском (этот скрипт умеет искать их) | Проблемы активации или конфликт лицензий без удаления Office |
| [Unlicense](https://github.com/pbowden-msft/Unlicense) | Консольный инструмент снятия лицензии Office 365/2021/2019/2016 для Mac, ключи `--All`, `--O365`, `--Volume`, `--ForceClose`, `--DetectOnly` | Неофициальный (репозиторий частного аккаунта), 43 коммита, дата последнего изменения на странице не видна | Когда лицензионный инструмент Microsoft не помог; проверьте инструмент на тестовой учётной записи |
| [Office-Reset](https://office-reset.com/changelog/) | Сброс и переустановка приложений, сброс OneAuth, чистка связки ключей и остатков OneDrive/Teams | Последняя версия 2.0 Beta 1 от 25.11.2023, заявлена поддержка до Office 16.79 и macOS Sonoma, не обновляется | Если нужен сброс отдельного приложения, а не полное удаление; на новых версиях Office и macOS работа не проверена |
| [qsor27/office-mac-uninstaller](https://github.com/qsor27/office-mac-uninstaller) | Скрипт по инструкции Microsoft: приложения, контейнеры, системные файлы, чеки (`pkgutil`), с подтверждениями; заявлены Microsoft 365, Office 2024, 2021, 2019 | Переписан в 2025 году, небольшой проект (2 коммита) | Альтернатива с английским интерфейсом |
| [snandaworld/MS-Office-Uninstall-Script-For-MacOS](https://github.com/snandaworld/MS-Office-Uninstall-Script-For-MacOS) | Форк исходного скрипта плюс отдельный скрипт резервной копии Outlook | Даты последнего изменения на странице не видны | Если нужен отдельный скрипт копии Outlook |
| [demureiskander/Microsoft-Removal-Tool-for-macOS](https://github.com/demureiskander/Microsoft-Removal-Tool-for-macOS) | Удаляет **все** продукты Microsoft (в том числе Defender, Teams) и записи связки ключей по словам `microsoft`, `office`, `live.com` | Заявлены Ventura, Sonoma, Sequoia; вопросов перед удалением нет | Только если нужно стереть всё от Microsoft |

Коммерческие деинсталляторы (например, CleanMyMac или BuhoCleaner) тоже удаляют Office вместе с остатками, но это платные программы, и их набор путей неизвестен.

## Ссылки

Microsoft не предоставляет официальную программу удаления, но инструкции есть на сайте:

1. [How to completely remove Office for Mac 2011][1]
2. [Troubleshoot Office for Mac issues by completely uninstalling before you reinstall][2]

## Лицензия

[MIT](LICENSE)

  [1]: https://support.microsoft.com/en-us/kb/2398768
  [2]: https://support.microsoft.com/en-us/office/troubleshoot-office-for-mac-issues-by-completely-uninstalling-before-you-reinstall-ec3aa66e-6a76-451f-9d35-cba2e14e94c0?omkt=en-us&ui=en-us&rs=en-us&ad=us

---

# English

[Русская версия](#удаление-microsoft-office-для-mac)

## Microsoft Office for Mac uninstaller

An interactive shell script that completely removes Microsoft Office for Mac 2021/2024/365. Before removal it can save your Outlook data, and a second script puts it back into the new installation.

The scripts were tested on Office 2021, 2024 and 365. The paths of older versions (2011, 2016, 2019) are still built into the script, but it has not been tested on them.

**Not sure where to start? [Step-by-step guide: reinstall Office from scratch](docs/userguide/reinstall-office.md#english).**

[Usage](#usage) · [Restoring Outlook](#restoring-the-outlook-profile) · [Removing MAU](#removing-microsoft-autoupdate) · [Where to download and how to activate](#where-to-download-office-and-how-to-activate) · [Other solutions](#other-solutions)

### What it does

- Before asking anything it checks what is actually left: system files, profile, Outlook data, installer receipts, keychain, Dock icons.
- Offers automatic scenarios with a single confirmation and selective removal. Automatic cleanup ends with a second scan.
- The mail backup scenario compares the Outlook backup with the original before removal.
- OneDrive and Defender can be removed separately in selective mode.
- Passwords are never read. Automatic cleanup targets only uniquely identified Office Identities and OneAuthAccount entries.
- The interface language follows macOS: Russian or English.

### Usage

The script runs straight from the network: no download and no options needed. Quit all Office apps and run in Terminal:

```
sh -c "$(curl -fsSL https://raw.githubusercontent.com/f0nwa/OfficeUninstall/master/office_uninstaller.sh)"
```

At the start the script warns that you will need the local password of your macOS account (characters are not shown while typing) and requests administrator rights itself. Running it as `sudo sh -c "…"` works too, and `sudo su` is **not** needed: the script detects the real user itself.

Enter a menu number or press Enter or 0 to exit. After a scenario, press **Enter** to return to the menu or **0** to exit. Command-line options run once and exit. For a local copy, run `sh office_uninstaller.sh` in the project folder. To go straight to a scenario, append the corresponding option.

| Menu | Scenario | Option |
|---|---|---|
| 1 | Scan without changing anything | `--scan` |
| 2 | Reset licenses and sign-in while keeping applications and mail | `--reset` |
| 3 | Back up Outlook to the Desktop, verify it, then remove Office and the local profile | `--keep-mail` |
| 4 | Remove Office and **permanently delete local mail without a backup** | `--clean` |
| 5 | Select components individually, including OneDrive and Defender, and confirm each keychain entry | `--uninstall` |
| 6 | Select a license backup and restore without overwriting newer licenses | `--restore-licenses PATH` |

**Options 2–4** show the plan and ask for a single confirmation. The default is “no”. macOS may request additional permissions. Options 3 and 4 require Full Disk Access and remove Microsoft AutoUpdate. Option 3 cancels removal if backup verification fails.

License changes affect all Mac users. The script removes matching sign-in entries for all accounts in the current profile and moves associated OneAuth files to backups. Other Microsoft apps may sign you out. OneDrive and Defender stay installed. Option 6 restores licenses only.

To [switch to LTSC without reinstalling](docs/userguide/reinstall-office.md#switching-to-office-ltsc-standard-2024-without-reinstalling), choose option 2. Run `sh office_uninstaller.sh --reset-licenses` to keep sign-in entries or use `--reset-auth` for selective sign-in cleanup without changing licenses.

Restarting the computer afterwards is recommended, especially before reinstalling Office; otherwise it is not required.

The interface is colored and shows an animation during long operations. Colors are turned off with `NO_COLOR=1` or when the output is not a terminal.

### Restoring the Outlook profile

If you agreed to the Outlook data backup, it is on the Desktop in the folder `OfficeUninstall-backup-YYYYMMDD-HHMMSS`. Install Office, quit all Office apps and run in Terminal (no password needed, do not use `sudo`):

```
sh -c "$(curl -fsSL https://raw.githubusercontent.com/f0nwa/OfficeUninstall/master/office_restore.sh)"
```

What the script does:

1. Checks "Full Disk Access" for Terminal and asks you to grant it if needed.
2. Checks that Outlook is installed and Office apps are closed.
3. Finds the `OfficeUninstall-backup-*` folder on the Desktop. If there are several it lets you choose; you can also pass your own folder as an argument. Warns about an incomplete backup.
4. If the containers do not exist yet, starts Outlook itself so macOS creates them, then closes it again.
5. Saves the current Outlook data to the Desktop as `OfficeUninstall-before-restore-*`, copies the data from the backup and checks the number of files.

When it finishes, the script suggests turning "Full Disk Access" off again if it was granted during the run.

Good to know:

- IMAP, Exchange and Microsoft 365 mail is pulled from the server again, but after restoring you may need to sign in to the account once more.
- Restore the backup into the same or a newer Outlook version: an older one may not open the database.
- Do not delete the backup folder until you are sure everything is in place.

<details>
<summary>The same by hand</summary>

The folders inside the backup mirror the original locations, so put them back:

| Folder in the backup | Where to put it |
|---|---|
| `com.microsoft.Outlook` | `~/Library/Containers/` |
| `UBF8T346G9.Office` | `~/Library/Group Containers/` |

1. Install Office and launch Outlook once so macOS creates the containers with the right permissions. Then quit Outlook completely (Cmd+Q).
2. In Finder press Cmd+Shift+G and open `~/Library/Containers`. Move `com.microsoft.Outlook` from the backup there and confirm the replacement. Do the same for `UBF8T346G9.Office` in `~/Library/Group Containers`.
3. Launch Outlook: the profile and local data should be back.

If Finder refuses to replace the folders (containers are protected by macOS), use Terminal. Substitute the name of your backup folder:

```
cd ~/Desktop/OfficeUninstall-backup-YYYYMMDD-HHMMSS
osascript -e 'quit app "Microsoft Outlook"'
rsync -a com.microsoft.Outlook/ ~/Library/Containers/com.microsoft.Outlook/
rsync -a UBF8T346G9.Office/ "$HOME/Library/Group Containers/UBF8T346G9.Office/"
```

Terminal may need "Full Disk Access" (System Settings → Privacy & Security).

</details>

### Removing Microsoft AutoUpdate

Office is updated through Microsoft AutoUpdate (MAU): a separate app with background services that checks for updates on its own after installation. If you do not need it, it can be removed without touching Office itself. The main script removes MAU together with all of Office, while this one is for when Office is already installed again.

Close the MAU windows if they are open and run in Terminal:

```
sh -c "$(curl -fsSL https://raw.githubusercontent.com/f0nwa/OfficeUninstall/master/office_remove_mau.sh)"
```

The script warns about the macOS account password and requests administrator rights itself (`sudo su` is not needed). Then it checks what is left of MAU and asks for confirmation (default "no"). If you agree, it stops the background services and removes:

- `/Library/Application Support/Microsoft/MAU2.0` (the Microsoft AutoUpdate app and Update Assistant);
- `/Library/LaunchAgents/com.microsoft.update.agent.plist`;
- `/Library/LaunchDaemons/com.microsoft.autoupdate.helper.plist`;
- `/Library/PrivilegedHelperTools/com.microsoft.autoupdate.helper`.

Good to know:

- Afterwards "Check for Updates" in Office stops working: install updates by hand by downloading the installer from Microsoft.
- Reinstalling or updating Office may bring MAU back: just run the script again.
- If MAU is already gone, the script says so and changes nothing.

### Where to download Office and how to activate

**Where to download.** Microsoft publishes current installers on the [Update history for Office for Mac](https://learn.microsoft.com/en-us/officeupdates/update-history-office-for-mac) page. It has the install package for the whole Office suite (with or without Microsoft Teams) for a new installation, and update packages for individual apps (Word, Excel, PowerPoint, Outlook, OneNote). Download links are given only for the latest releases, and only the newest version is supported. The page has no standalone installers for each app.

**How to activate.** Office must be activated before you use Outlook: without activation the mailbox cannot be used.

- **Microsoft 365 (subscription).** Launch any Office app and sign in with an account that has an active subscription.
- **Office LTSC 2024 and 2021 for Mac under a volume license.** Activated by the Volume License (VL) Serializer: a `.pkg` package that you run on a Mac where Office is installed. Only a volume licensing administrator can download it: [Microsoft 365 admin center](https://admin.microsoft.com/) → Billing → Your products → Volume licensing → the Download and keys tab, search for "Office LTSC Standard for Mac 2024" or "2021". Details are in [Microsoft's documentation](https://learn.microsoft.com/en-us/microsoft-365-apps/mac/volume-license-serializer). The script checks license files in `/Library/Preferences/` and folders under `/Library/Microsoft/Office/Licenses/*/Perpetual/`.

If you moved licenses to a backup, run the VL Serializer again to activate Office LTSC. For a Microsoft 365 subscription it is enough to sign in again.

### Other solutions

These are the tools I checked at the time of writing (October 2026). I did not find a separate official Office uninstaller for Mac: Microsoft provides only a manual removal guide and a license removal tool.

| Solution | What it does | Status | When to use |
|---|---|---|---|
| [Microsoft complete-removal guide](https://support.microsoft.com/en-us/office/troubleshoot-office-for-mac-issues-by-completely-uninstalling-before-you-reinstall-ec3aa66e-6a76-451f-9d35-cba2e14e94c0) | Manual removal of apps, system files and `~/Library` folders in Finder | Official, maintained by Microsoft | When you want to check what is removed or do the steps by hand |
| [Microsoft License Removal Tool](https://support.microsoft.com/en-us/microsoft-365-activation-licensing/how-to-remove-office-license-files-on-a-mac) | Licenses only (Microsoft 365, Office 2024 and 2021 for Mac), does not remove the apps | Official, current. In the project author's experience it did not remove the Microsoft 365 license on some builds: signing out of the account in Office apps and deleting the Office keychain entries before running it helps (this script can find them) | Activation problems or license conflicts without removing Office |
| [Unlicense](https://github.com/pbowden-msft/Unlicense) | Command-line tool that removes the Office 365/2021/2019/2016 for Mac license, options `--All`, `--O365`, `--Volume`, `--ForceClose`, `--DetectOnly` | Unofficial (a personal account repository), 43 commits, last change date not visible on the page | When Microsoft's license tool did not help; try it on a test account first |
| [Office-Reset](https://office-reset.com/changelog/) | Resets and reinstalls apps, resets OneAuth, cleans the keychain and OneDrive/Teams leftovers | Latest version 2.0 Beta 1 from 2023-11-25, claims support up to Office 16.79 and macOS Sonoma, not updated | When you need to reset one app rather than remove everything; not verified on newer Office and macOS versions |
| [qsor27/office-mac-uninstaller](https://github.com/qsor27/office-mac-uninstaller) | Script following Microsoft's guide: apps, containers, system files, receipts (`pkgutil`), with confirmations; Microsoft 365, Office 2024, 2021, 2019 claimed | Rewritten in 2025, small project (2 commits) | An alternative with an English interface |
| [snandaworld/MS-Office-Uninstall-Script-For-MacOS](https://github.com/snandaworld/MS-Office-Uninstall-Script-For-MacOS) | Fork of the original script plus a separate Outlook backup script | Last change date not visible on the page | When you need a separate Outlook backup script |
| [demureiskander/Microsoft-Removal-Tool-for-macOS](https://github.com/demureiskander/Microsoft-Removal-Tool-for-macOS) | Removes **all** Microsoft products (including Defender, Teams) and keychain entries matching `microsoft`, `office`, `live.com` | Ventura, Sonoma, Sequoia claimed; no confirmation before removal | Only if you want to wipe everything from Microsoft |

Commercial uninstallers (for example CleanMyMac or BuhoCleaner) also remove Office with its leftovers, but they are paid programs and the set of paths they remove is not known.

### References

Microsoft does not provide an official uninstaller, but there are guides on its website:

1. [How to completely remove Office for Mac 2011][1]
2. [Troubleshoot Office for Mac issues by completely uninstalling before you reinstall][2]

### License

[MIT](LICENSE)
