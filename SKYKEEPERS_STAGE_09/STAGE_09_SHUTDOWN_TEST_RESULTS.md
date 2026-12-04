# Stage 0.9 — результаты shutdown hotfix

## Текущая сборка e149783, версия Place 11

Реальный Cloud/Studio: PlayerRemoving в ходе быстрого Stop и затем BindToClose дождался записи rev 7; в отдельном тесте PlayerRemoving закончил запись rev 9 до BindToClose. Независимое чтение Cloud и повторный вход подтвердили 0 Cloudwood / 15 SC, затем 0 / 20 SC; lock освобождён. События: `current_build_cloud_run1.log` и `current_build_cloud_run2.log`. Продажи LOCAL_ONLY до подтверждения записи. В реальном двухклиентском тесте также наблюдался успешный autosave rev 5 (`current_build_two_clients.log`); облачное чтение до shutdown показало его содержимое и активный lock.

Расширенный fault injection для текущего `PlayerDataService` — 3/3 MOCK PASS в `late_autosave_close.luau`: ровно одно освобождение после позднего autosave, сохранение timeout/неуспеха при ошибке и отказ устаревшего владельца. Два независимых сервера и настоящая ошибка облака не воспроизведены. Полные результаты и ограничения — `STAGE_09_HARDENING_RESULTS.md`.

Источник локальных результатов — `hotfix_regression.log`; трассы — `shutdown_coordinator_hotfix.log`, `hotfix_studio_trace_run1.log`, `hotfix_studio_trace_run2.log` и `hotfix_two_client_trace.log`. Mock-записи не являются Cloud. Таблицы фиксируют отдельные проверки, а не число уникальных строк лога.

| Проверка | Ожидается | Наблюдается | Статус |
|---|---|---|---|
| A: PlayerRemoving до BindToClose | Завершение записи ожидается | Mock, одна финальная запись | PASS |
| B: BindToClose во время PlayerRemoving | Ждёт уже начатую запись | Mock ожидает; также наблюдалось в двух Studio Stop | PASS |
| C: BindToClose до PlayerRemoving | Второй close присоединяется | Mock CLOSE_JOINED | PASS (mock) |
| D: autosave и close | Финальный свежий снимок | Mock revision 1, lock снят | PASS (mock) |
| E: два close | Один управляющий процесс | Mock, один final write плюс acquire | PASS (mock) |
| F: задержка UpdateAsync | Операция отслеживается до ответа | Mock PENDING → SUCCEEDED | PASS (mock) |
| G: ошибка UpdateAsync | Не выдавать успех | Mock FAILED_OR_UNCERTAIN, lock остаётся | PASS (mock) |
| H: ответ потерян после записи | Не выдавать гарантированный исход | Mock запись прошла, итог неопределённый | PASS (mock) |
| I: продажа до закрытия | Атомарный снимок 0/5 | Mock revision 2, lock снят | PASS (mock) |
| J: продажа после close | Отклонить мутацию | Mock продажа отклонена | PASS (mock) |
| K: несколько профилей | Независимые закрытия | Mock два профиля; отдельно два реальных клиента | PASS |
| L: срок ожидания | Нет ложного успеха | Mock TIMEOUT_UNCERTAIN | PASS (mock) |
| Старый revision | Отклонить устаревшую запись | Mock отклонена | PASS (mock) |
| Быстрый выход 1 | Сохранить продажу | Studio + Cloud: 0 Cloudwood, 5 SC, revision 2, lock отсутствует | PASS |
| Быстрый выход 2 и тот же UserId | Сохранить и загрузить новую продажу | Studio + Cloud: 0 Cloudwood, 1 Starbloom, 10 SC, revision 5, lock отсутствует; повторный вход совпал | PASS |
| Два Studio клиента | Раздельные награды и остатки | Игроки собрали и продали; Cloud 5 и 30 SC, отдельные записи rev 2, lock отсутствуют | PASS |
| Реальные независимые серверы | Отсутствие конфликта владельцев | Не запущены два отдельных игровых сервера | NOT TESTED |
| Сбой процесса / сети после Cloud write | Корректный неизвестный исход | Только mock, реальная авария не проверена | NOT TESTED |
| iPhone 13 HUD | Видимый корректный HUD | Эмулятор показал Cloudwood 0 / 10 SC; не физический телефон | PASS (визуально) |
| Полная мобильная интеракция после hotfix | Сбор и продажа касанием | В рамках этого hotfix отдельно не повторена | NOT TESTED |
| Сохранение / reopen | Модули и данные доступны после открытия | Place version 8 закрыт и повторно открыт, модули и остров найдены; Play загрузил 0/1/10 | PASS |
| Интеграционная регрессия всех сценариев | Подтвердить все взаимодействия нового кода | Реальные сбор/торговля/два клиента + mock; не исчерпывающая регрессия | NOT TESTED |

## Локальные наборы

Stage09: ProfileCore 17/17, service 12/12, service concurrency 11/11, mock failures 6/6, integrated mock 17/17, integrated failures 30/30, новый coordinator 13/13 — всего 106/106. Stage08 22/22, Stage07 23/23, Stage06 17/17, Stage04 51/51 — **предыдущие исходные файлы**, 113/113, не доказательство всей новой интеграции. Итого 219 PASS, 0 FAIL в перечисленных наборах; NOT TESTED из таблицы не включены. Luau analyzer: код 0 для выбранных новых/изменённых автономных модулей и теста.
