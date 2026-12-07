THE ROCK STAR · КАМЕНЬ-ЗАДИРА
Пак из 14 звуков для 3D MOBA

Формат каждого файла — mono WAV, PCM 16 бит, 48 кГц.
Громкость шагов, ударов и проката уже выставлена относительно друг друга.

ДВИЖЕНИЕ И АТАКИ

walk_step_left.wav и walk_step_right.wav — чередовать в момент касания земли.
attack_right_hit.wav и attack_left_hit.wav — включать при попадании, выбирая
соответствующий вариант атаки.

СПОСОБНОСТИ

Q «Под камнем»
q_hide_enter.wav — герой ныряет под валун, камень закрывает укрытие.
q_hide_exit.wav — герой вылезает, в том числе при досрочном завершении Q.

W «Запасной мозг»
w_spare_brain.wav — бульканье и короткий перелив при появлении мозга.
Включать один раз у цели, когда усиление начинает действовать.

E «Тяжёлые тычки»
e_heavy_hit.wav — низкий каменный акцент поверх звука обычного попадания.
Включать при срабатывании пассивки.

R «Рок-н-ролл»
r_rock_and_roll_start.wav — герой запрыгивает на валун, звучит гитарный акцент.
r_rock_and_roll_loop.wav — непрерывный прокат валуна, один цикл 2,56 сек.
r_rock_and_roll_bounce.wav — отскок от дерева, стены или здания.
r_rock_and_roll_hit.wav — столкновение с вражеским героем.
r_rock_and_roll_stop.wav — торможение и оседание валуна.
При начале движения запустить прокат на отдельном проигрывателе.
Отскоки и попадания проигрывать поверх проката. При завершении R плавно убрать
прокат за 0,1–0,15 сек и включить остановку. При смерти тоже остановить прокат.

ГИБЕЛЬ

death_fall.wav — падение героя. Основной удар о землю звучит примерно
через 0,23 сек после начала файла.

ИМПОРТ ПРОКАТА В GODOT

В файле r_rock_and_roll_loop.wav записана петля на всю длину. При импорте
выбрать Edit > Loop Mode > Detect from WAV. Снять Edit > Trim для петли
и оставить Edit > Normalize выключенным, чтобы сохранить баланс пакета.
https://docs.godotengine.org/en/latest/tutorials/assets_pipeline/importing_audio_samples.html

ИСТОЧНИКИ ЗАПИСЕЙ

Joseph Sardin / BigSoundBank, CC0
Камни — https://bigsoundbank.com/fall-of-stone-s1022.html
Скольжение камня — https://bigsoundbank.com/tombstone-opening-s0580.html
Гравий — https://bigsoundbank.com/bike-on-gravel-mtb-1-s1284.html
Брызги — https://bigsoundbank.com/splash-small-5-s1533.html
Водяные пузыри — https://bigsoundbank.com/water-bubbles-s0150.html
Хлопки — https://bigsoundbank.com/slaps-s0597.html
Холщовая сумка — https://bigsoundbank.com/canvas-bag-on-floor-s0576.html

Versilian Studios, VSCO 2 Community Edition
Большой барабан и глокеншпиль
https://github.com/sgossner/VSCO-2-CE
