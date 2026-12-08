# ClipStack AHK

Une pile de presse-papiers pour Windows. Copie plusieurs éléments, puis colle-les du plus récent au plus ancien, directement dans l’application où tu travailles.

<table>
<tr>
<td align="center"><img src="docs/images/pile.png" alt="Pile avec trois éléments, dont une image et le sommet surligné en bas"><br>Pile avec plusieurs éléments</td>
<td align="center"><img src="docs/images/pile-vide.png" alt="Pile vide avec le dernier collage toujours disponible"><br>Pile vide</td>
</tr>
</table>

## Raccourcis

| Geste | Effet |
| --- | --- |
| `Ctrl+C` | L’application copie normalement. Si le presse-papiers change, le nouvel élément entre dans la pile. |
| `Ctrl+C` sans nouvelle copie | Affiche la pile. Si tu maintiens les touches, elle reste visible jusqu’au relâchement, puis encore 1,3 seconde. |
| `Ctrl+V` | Colle dès l’appui, puis retire le sommet. |
| `Ctrl+Shift+V` | Colle en conservant le sommet. Ce raccourci remplace le collage sans mise en forme dans les applications qui l’utilisent déjà. |

Copie **A**, puis **B**. Avec `Ctrl+V`, tu obtiens **B**, puis **A**. La pile est alors vide et les collages suivants réutilisent **A**. Une nouvelle copie reprend la pile à un élément.

L’aperçu apparaît en haut à droite de l’écran actif sans prendre le focus. Il montre jusqu’à cinq éléments, du plus ancien au plus récent, et surligne le sommet en bas. Les textes abrégés indiquent leur nombre de lignes. Les images bitmap ont une vignette.

## Installation

1. Installe [AutoHotkey v2](https://www.autohotkey.com/).
2. Télécharge [ClipStack.ahk](https://github.com/lsarrazi/clipstack-ahk/raw/refs/heads/main/ClipStack.ahk), garde-le dans un dossier de ton choix, puis double-clique dessus.
3. Pour le lancer automatiquement à l’ouverture de ta session, crée un raccourci vers le script, ouvre `shell:startup` avec `Win+R` et dépose le raccourci dans le dossier qui s’ouvre.

Pour arrêter ClipStack, fais un clic droit sur son icône AutoHotkey dans la zone de notification, puis choisis **Exit**.

## Fonctionnement

ClipStack observe les changements du presse-papiers Windows, y compris les copies faites depuis un menu. Il garde en mémoire les formats que `ClipboardAll()` peut récupérer, avec un aperçu séparé pour l’affichage. Certains formats propres à une application peuvent manquer à la restauration.

Le collage ordinaire par `Ctrl+V` est transmis à l’application. ClipStack attend ensuite environ 100 ms avant de préparer l’élément précédent, à condition qu’aucune nouvelle copie n’ait changé le presse-papiers entre-temps. Deux collages très rapprochés peuvent donc utiliser le même élément.

La pile et le dernier collage restent en mémoire pendant l’exécution du script. Au démarrage, le contenu courant du presse-papiers peut constituer le premier élément.
