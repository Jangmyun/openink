<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Icône de l’app OpenInk">
</p>

<p align="center">
  <a href="README.md">English</a> · <a href="README.ko.md">한국어</a> · <a href="README.ja.md">日本語</a> · <a href="README.zh-Hant.md">繁體中文</a> · <a href="README.de.md">Deutsch</a> · <a href="README.fr.md">Français</a> · <a href="README.es.md">Español</a> · <a href="README.pt-BR.md">Português (Brasil)</a> · <a href="README.it.md">Italiano</a>
</p>

# OpenInk

Une app open source de notes manuscrites pour iPad, où l’écriture manuscrite devient des blocs.

**[Télécharger dans l’App Store](https://apps.apple.com/app/id6843277494)** (gratuite, iPadOS 26 ou version ultérieure)

OpenInk vise à couvrir ce que font GoodNotes et Notability (sensation d’écriture, annotation de PDF,
synchronisation audio, recherche dans l’écriture manuscrite) et y ajoute une toile infinie ainsi que des formats de blocs
(graphiques, cartes mentales, tableaux blancs) qui vivent soit au sein d’une note, soit comme note à part entière.

> État : précoce. Disponible sur l’App Store ; les notes se synchronisent entre appareils via iCloud Drive.

## Fonctionnalités

- **Notes infinies** sur une feuille dessinée par le GPU (points, grille, lignes, n’importe quelle couleur) qui reste fluide pendant le zoom, avec des
  **cadres** : des zones nommées que l’on déplace avec leur contenu, vers lesquelles on peut sauter et que l’on peut partager séparément.
- **Notes à pages** : A4 ou Letter, portrait ou paysage, modèles lignés, quadrillés, à points ou Cornell,
  page suivante automatique, aperçu des pages pour s’y rendre, réorganisation par glisser, insertion et suppression de pages, signets de page.
- **Importation** de PDF, d’images et de documents (Word, PowerPoint, Excel, HTML, RTF, texte) en notes à pages.
- **PDF** : écrire sur les PDF importés (en tuiles, nets à tout niveau de zoom) ; leur texte est consultable par la recherche,
  leur table des matières se trouve dans le menu des pages, et des pages vierges peuvent être insérées entre leurs pages.
- **Fenêtre de zoom** pour écrire petit, une **mini-carte** pour les notes infinies et la **recherche dans la note**.
- **Stylos** : stylo à bille, stylo plume, crayon, feutre fin et surligneur, emplacements de couleur et d’épaisseur modifiables,
  couleurs récentes, stylos favoris, deux modes de gomme.
- **Ruban cache** pour s’auto-évaluer : tracez une bande opaque sur une réponse, touchez-la pour la révéler ou la masquer à nouveau ;
  masquez ou révélez tous les rubans d’un coup ; tracez et maintenez pour obtenir une bande droite ou une forme, comme avec les stylos. Les exportations impriment les rubans masqués, pour un quiz.
- **Tampons** : touchez 👍 ❤️ ⭐️ ✅ ❓ ❗️ 🔥 💡 sur une note pour la marquer, touchez à nouveau pour en retirer un.
- **Lasso** : entourez des tracés, des images, des zones de texte et des tableaux pour les sélectionner, puis faites glisser le cadre pour le déplacer, son coin pour
  le redimensionner ou sa poignée supérieure pour faire pivoter les tracés ;
  touchez-le pour couper, copier, dupliquer et supprimer, ou **Convertir en texte** : l’écriture manuscrite est lue sur l’appareil (Vision, dans les
  langues de l’appareil ou dans une langue choisie dans Réglages), conservée dans ses lignes d’origine et affichée pour correction avant Copier ou Partager.
- **Tracer et maintenir** pour transformer une ligne, un cercle, un rectangle ou un triangle approximatif en une forme nette.
- **Apple Pencil** : toucher deux fois et presser (palette rapide), toucher avec deux doigts pour annuler, avec trois doigts pour rétablir.
- **Barre d’outils mobile** : ancrez-la sur n’importe quel bord ou laissez-la flotter ; touchez-la longuement pour choisir et réorganiser ses éléments.
  Touchez à nouveau le stylo pour passer du stylo à bille au stylo plume, au crayon et au monoligne.
- **Photos et zones de texte** dans les notes, avec annulation, tailles de police et une zone qui reste au-dessus du clavier.
  Touchez longuement un espace vide (ou appuyez sur ⌘V) pour y coller une image, du texte ou des tracés copiés, y compris depuis un autre
  appareil Apple grâce au Presse-papiers universel.
- **Retouche photo** : recadrage (non destructif, réinitialisable), opacité, bordure, coins arrondis et rotation libre
  grâce à une poignée au-dessus de l’image (aimantée aux angles droits), à l’identique à l’écran, dans les exportations et les vignettes.
- **Bibliothèque** : parcourez-la comme le Finder (Toutes les notes et chaque dossier affichent ensemble leurs dossiers et leurs notes),
  avec des dossiers imbriqués (fil d’Ariane, barre latérale repliable, déplacement d’un dossier par
  menu ou par glisser, une couleur et une icône SF Symbol ou emoji par dossier), un mode de sélection pour déplacer, ajouter aux favoris ou supprimer plusieurs notes à la fois
  (ou les faire glisser sur un dossier), Récents, favoris, tri des dossiers et des notes par date ou par nom (dossiers en haut ou mélangés)
  ou dans votre propre ordre par glisser, et recherche dans les titres, l’écriture manuscrite (Vision, dans les mêmes langues que Convertir en texte ;
  l’index est relu progressivement lorsqu’elles changent) et le texte des PDF.
- **Enregistrement audio** synchronisé avec l’écriture : enregistrez un cours ou une réunion tout en écrivant ; à la lecture, l’encre écrite à ce moment est surlignée, et toucher l’encre y mène directement. AAC compact conservé dans la note, enregistrement possible écran verrouillé, et dictée sur l’appareil pour le rendre consultable par recherche.
- **Documents texte** : une note saisie au clavier avec titres, listes, citations, tableaux et bandes de croquis manuscrits sur une seule page continue, Outils d’écriture d’Apple sur les appareils compatibles, export en PDF, Markdown ou texte brut.
- **Maths** : formules LaTeX saisies au clavier, composées nettement sur la toile et dans les PDF, avec un éditeur à aperçu en direct ; graphes de fonctions, graphiques, cartes mentales, organigrammes, notes adhésives et tableaux qui fonctionnent comme de petites bases de données (colonnes typées, tri, filtre).
- **Onglets et côte à côte**, comme dans un navigateur : les notes ouvertes restent en onglets ; deux notes peuvent partager un
  onglet côte à côte (une paire liée dans la barre d’onglets), avec une poignée pour ajuster leurs largeurs.
- **Bibliothèque, en plus** : tags, Suppressions récentes (30 jours), sauvegarde et restauration, ouverture des notes dans des fenêtres séparées.
- **Partage en PDF ou PNG** avec le papier, les pages PDF, les images, le texte et les tracés, fidèle à l’écran : les tracés au stylo à bille et au monoligne restent vectoriels dans les PDF.
- Interface en **coréen, anglais, japonais, chinois traditionnel, allemand, français, espagnol, portugais du Brésil et italien**.

## Principes

- **Tout est un bloc.** Les groupes de tracés, le texte, les cadres et les futurs formats partagent un même arbre de blocs,
  si bien que notes à pages, notes infinies et documents texte se convertissent les uns en les autres.
- **Local d’abord.** Les notes résident sur l’appareil et se synchronisent via iCloud. Aucun serveur.
- **Libre et ouvert.** Sous licence AGPL-3.0, sans offre payante : quiconque s’appuie sur OpenInk publie aussi son code source.

## Organisation du projet

```
App/                      SwiftUI app (iPadOS 26+)
Packages/OpenInkCore/     Block model and storage, platform-independent and unit-tested
docs/                     Architecture, development guide, decision records, roadmap and todo
project.yml               XcodeGen spec (the .xcodeproj is generated, not committed)
AGENTS.md                 Working rules for contributors and AI agents
```

## Premiers pas

Prérequis : Xcode 27+, [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen generate
open OpenInk.xcodeproj
```

Lancer les tests du noyau sans Xcode :

```sh
cd Packages/OpenInkCore && swift test
```

La compilation, les vérifications sur appareil avec les arguments de lancement de débogage, les autotests et la localisation sont décrits dans
[docs/development.md](docs/development.md).

## Contribuer

Les rapports de bugs, les idées et les pull requests sont les bienvenus, en coréen ou en anglais.

- [CONTRIBUTING.md](CONTRIBUTING.md) : comment signaler des issues et envoyer des pull requests
- [AGENTS.md](AGENTS.md) : règles de travail communes aux personnes et aux agents IA (Claude Code, Codex, Copilot, …)
- [Registres de décisions](docs/decisions/README.md) : ce que le mainteneur a décidé, et pourquoi
- [Architecture](docs/architecture.md) et le [plan des documents](docs/README.md)

## Licence

[GNU AGPL-3.0](LICENSE) (ou ultérieure), avec une permission supplémentaire de distribution via des boutiques d’apps comme l’App Store d’Apple, à condition que le code source complet soit publié ; voir [NOTICE.md](NOTICE.md) ([0027](docs/decisions/0027-copyleft-license.md)). Le code publié avant le 13/12/2026 était sous licence MIT.

Tiers : [SwiftMath](https://github.com/mgriebling/SwiftMath) (MIT) avec ses polices mathématiques (GUST Font License, SIL OFL 1.1), pour les blocs de formules ([0021](docs/decisions/0021-math-blocks.md)). L’app les répertorie dans Réglages › Licences open source.
