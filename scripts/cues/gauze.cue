# The light theme for blood; give it a settings.json with "appearance": "light", "light_theme": "Gauze".
size 560 300
key cmd-a
type # Field dressing\nblood = 5 l\nlost = 1.2 l\nblood - lost\n- [ ] Gauze\n- [ ] Coffee\n
wait 0.5
click 33 218
wait 0.8
shot docs/screenshots/gauze.png
