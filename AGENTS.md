# Frappe

App de barre des menus qui joue un son de clavier mécanique à chaque touche. Un paquet Swift sans projet
Xcode : le module `FrappeKit` (`Sources/FrappeKit/`) porte tout l'outil, l'app autonome
(`Sources/Frappe/main.swift`) l'affiche seule, et l'app Tray (`~/dev/alex/tray`) le regroupe avec les
autres sous une seule icône.

- **Les sons** sont des packs au format de Mechvibes (https://mechvibes.com), ajoutés depuis le menu et
  rangés dans `~/Library/Application Support/Frappe/Packs/`. Aucun n'est dans le dépôt : la plupart sont
  réservés à un usage personnel. La plupart n'ont qu'un extrait par touche,
  qui contient la descente et la remontée : `SoundPack` les sépare, sinon chaque appui sonne deux fois. Aucun son de Klack : ils ne sont pas libres.
- **L'autorisation** : « Surveillance de l'entrée ». `KeyListener` ne lit que le code de la touche et
  son sens, et macOS ne transmet rien pendant la saisie d'un mot de passe.
- **Le retard** : une file pour l'écoute, une autre pour le son, des blocs de 128 échantillons. Le
  moteur audio s'arrête après 20 s sans frappe : en marche, il empêche le Mac de s'endormir.
- **Pendant un appel**, l'app hôte met `muted` : le micro du Mac entendrait les touches.
- **Construire** : `./build-app.sh` (dans `build/`) ou `./build-app.sh --install`. Un changement du
  module se publie dans Tray en reconstruisant Tray. **Vérifier** : `swift test`.
