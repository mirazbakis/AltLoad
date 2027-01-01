<div align="center">

<img src="docs/assets/logo.svg" width="120" height="120" alt="AltLoad">

# AltLoad

**Installez AltStore, SideStore et LiveContainer depuis votre iPhone, signés avec votre propre identifiant Apple. Pas d'ordinateur, pas de certificat partagé.**

**Fonctionne sous iOS 17.4 et versions ultérieures, y compris iOS 27.** Sans ordinateur sous iOS 27. Les versions plus anciennes nécessitent un fichier de jumelage, créé une seule fois sur un ordinateur.

[![Latest release](https://img.shields.io/github/v/release/mirazbakis/AltLoad?label=release&style=for-the-badge)](https://github.com/mirazbakis/AltLoad/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/mirazbakis/AltLoad/total?style=for-the-badge)](https://github.com/mirazbakis/AltLoad/releases)
[![iOS](https://img.shields.io/badge/iOS-17.4%2B-blue?style=for-the-badge)](#prérequis)
[![Stars](https://img.shields.io/github/stars/mirazbakis/AltLoad?style=for-the-badge)](https://github.com/mirazbakis/AltLoad/stargazers)
[![Discord](https://img.shields.io/badge/JOIN-5865F2?logo=discord&logoColor=white&style=for-the-badge)](https://discord.gg/KZQFCpcrss)

[Installer](https://altload.org/) · [Télécharger l'IPA](https://github.com/mirazbakis/AltLoad/releases/latest/download/AltLoad.ipa) · [Ajouter la source](https://altdirect.app/?url=https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json) · [Versions](https://github.com/mirazbakis/AltLoad/releases) · [Discord](https://discord.gg/KZQFCpcrss)

**[Ce que fait AltLoad](#ce-que-fait-altload) · [Prérequis](#prérequis) · [Obtenir AltLoad](#obtenir-altload) · [Premiers pas](#premiers-pas) · [Utiliser AltLoad](#utiliser-altload) · [Confidentialité](#votre-identifiant-apple-et-votre-vie-privée) · [Aide](#en-cas-de-problème) · [Compilation](#pour-les-développeurs)**

[English](README.md) · [简体中文](README.zh-Hans.md) · [Русский](README.ru.md) · Français · [한국어](README.ko.md) · [Türkçe](README.tr.md)

</div>

> [!CAUTION]
> **[altload.org](https://altload.org/) et ce dépôt sont les seules sources officielles.** AltLoad est gratuit et traite le mot de passe de votre identifiant Apple et vos données de jumelage : une copie provenant d'ailleurs pourrait être modifiée pour les voler. Vous en avez déjà utilisé une ? Supprimez-la et changez le mot de passe de votre identifiant Apple sur [account.apple.com](https://account.apple.com).

## Votre iPhone suffit

**Jumelez-le une fois, connectez-vous une fois, et AltLoad s'occupe du reste.** Il signe les apps avec votre propre identifiant Apple, les installe et peut les renouveler seul avant leur expiration. Pas de câble, pas d'attente devant un ordinateur, pas de certificat qui cesse de fonctionner du jour au lendemain.

<table>
<tr>
<td width="25%" align="center"><b>0</b><br><sub>ordinateur nécessaire sous iOS 27</sub></td>
<td width="25%" align="center"><b>Secondes</b><br><sub>pour actualiser une app, sans réinstallation</sub></td>
<td width="25%" align="center"><b>31</b><br><sub>actions Raccourcis pour tout automatiser</sub></td>
<td width="25%" align="center"><b>80</b><br><sub>langues</sub></td>
</tr>
</table>

- **Pour vos amis aussi.** Installez des apps sur l'iPhone d'un ami depuis le vôtre. Eux non plus n'ont pas besoin d'ordinateur
- **Fonctionne avec un identifiant Apple gratuit.** Un identifiant Apple payant fonctionne aussi, et ses apps durent bien plus longtemps
- **Compatible avec AltStore.** AltLoad est aussi un AltServer, donc AltStore peut actualiser sans ordinateur
- **Gratuit, sans publicité.** Votre mot de passe ne va qu'à Apple

## Ce que fait AltLoad

<table>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/install.svg" width="56" alt=""><br><b>Installez n'importe quelle app</b><br><sub>Magasins, émulateurs, sources, liens et vos propres IPA, un par un ou en file d'attente</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/friend.svg" width="56" alt=""><br><b>Les iPhone de vos amis aussi</b><br><sub>Jumelez l'iPhone d'un ami sous iOS 27 et installez-y un magasin ou une IPA, directement depuis le vôtre</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/refresh.svg" width="56" alt=""><br><b>Actualisez en quelques secondes</b><br><sub>Un nouveau profil en place, sans réinstallation. Automatiquement, avant l'expiration des apps</sub></td>
</tr>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/signing.svg" width="56" alt=""><br><b>Votre propre certificat</b><br><sub>Signé avec votre identifiant Apple, gratuit ou payant. Personne d'autre ne peut le révoquer pour tout le monde</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/customize.svg" width="56" alt=""><br><b>Faites-la vôtre</b><br><sub>Nom, icône, tweaks, identifiant de bundle, droits et plus, conservés à chaque mise à jour</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/jit.svg" width="56" alt=""><br><b>JIT intégré</b><br><sub>D'un geste, avec Siri ou depuis l'écran d'accueil, avec scripts et prise en charge de LiveContainer</sub></td>
</tr>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/data.svg" width="56" alt=""><br><b>Gardez vos données</b><br><sub>Sauvegardez une app, ou retirez-la de l'iPhone et retrouvez-la telle que vous l'aviez laissée</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/location.svg" width="56" alt=""><br><b>Réglez votre position</b><br><sub>Lieux, itinéraires à plusieurs étapes et fichiers GPX, KML ou GeoJSON</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/history.svg" width="56" alt=""><br><b>Revenez à une version précédente</b><br><sub>Chaque version installée, à un geste, tant qu'AltLoad ou une source la propose encore</sub></td>
</tr>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/shortcuts.svg" width="56" alt=""><br><b>Automatisez</b><br><sub>31 actions Raccourcis, Siri, liens, widgets et rappels</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/help.svg" width="56" alt=""><br><b>Sachez ce qui s'est mal passé</b><br><sub>Un bouton vérifie votre configuration, et les rapports de plantage expliquent simplement pourquoi une app s'est fermée</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/logs.svg" width="56" alt=""><br><b>Suivez une app en direct</b><br><sub>Lisez ce qu'une app écrit dans le journal pendant que vous l'utilisez, puis filtrez-le et partagez-le</sub></td>
</tr>
</table>

Chaque fonctionnalité est listée dans [Toutes les fonctionnalités](#toutes-les-fonctionnalités).

## Prérequis

| iOS | Fonctionne | Jumelage |
| :-- | :-- | :-- |
| **27 et versions ultérieures** | Oui | Sur l'iPhone, sans ordinateur |
| **26.4 à 26.x** | Oui | Importer un fichier de jumelage distant créé une fois sur un ordinateur avec [iloader](https://github.com/nab138/iloader) ou [idevice_pair](https://github.com/jkcoxson/idevice_pair) |
| **17.4 à 26.3** | Oui | Importer un fichier de jumelage créé une fois sur un ordinateur avec l'un ou l'autre outil |
| **17.3 et antérieures** | Non | Non pris en charge |

Vous avez aussi besoin de :

- **Un identifiant Apple.** Avec un identifiant gratuit, les apps durent 7 jours et vous pouvez en avoir 3 à la fois. Avec un compte développeur payant, elles durent un an
- **Mode développeur,** activé dans **Réglages › Confidentialité et sécurité › Mode développeur**
- **[WireGuard](https://apps.apple.com/app/wireguard/id1441195209)** depuis l'App Store. Il gère le tunnel « AltLoad », qui permet à l'iPhone de se connecter à lui-même. [Pourquoi c'est nécessaire](docs/FAQ.md#why-does-it-need-wireguard)
- **Le profil DNS AltLoad,** nécessaire pour toutes les méthodes d'installation. Vous le trouvez sur [altload.org](https://altload.org/)

## Obtenir AltLoad

Choisissez une méthode. Quelle que soit celle retenue, les apps installées ensuite par AltLoad sont signées avec votre propre identifiant Apple.

| Méthode | Idéal pour | Comment |
| :-- | :-- | :-- |
| **[Installation avec Apple ID](https://altload.org/altpair/)** | Votre propre certificat dès le départ, sous iOS 27 et versions ultérieures | [altpair](https://github.com/mirazbakis/AltPair) s'exécute dans l'app gratuite a-Shell mini et signe AltLoad sur votre iPhone |
| **[Installation directe](https://altload.org/direct)** | Le démarrage le plus rapide | Ouvrez la page dans Safari, ajoutez le profil DNS et touchez le bouton d'installation. Elle utilise un certificat partagé, donc elle peut être révoquée |
| **[AltStore ou SideStore](https://altdirect.app/?url=https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json)** | Vous en utilisez déjà un | Ajoutez la source et recevez les mises à jour depuis là |
| **[Votre propre outil de signature](https://github.com/mirazbakis/AltLoad/releases/latest)** | Vous signez vous-même les IPA | Téléchargez `AltLoad.ipa` depuis la dernière version |

Si AltLoad ne s'ouvre pas, faites confiance à son développeur dans **Réglages › Général › VPN et gestion de l'appareil**.

## Premiers pas

**1. Jumelez votre iPhone.** Vous le faites une seule fois. Si vous avez utilisé l'installation avec Apple ID, c'est déjà fait.

- **iOS 27 et versions ultérieures :** ouvrez **Outils › Jumeler** dans AltLoad, puis allez dans **Réglages › Confidentialité et sécurité › Mode développeur › Pair with AltLoad** et saisissez le code
- **iOS 17.4 à 26 :** touchez **Importer un fichier de jumelage** dans **Outils › Jumeler** et choisissez le fichier créé sur un ordinateur

**2. Activez le tunnel.** AltLoad l'ajoute à WireGuard depuis **Réglages › VPN**, ou depuis l'étape VPN de l'onglet Installer. Activez **AltLoad** dans WireGuard.

**3. Installez un store.** Choisissez-en un dans l'onglet **Installer** et connectez-vous avec votre identifiant Apple.

**4. Ajoutez d'autres apps.** Le menu **+** de l'onglet Installer contient **IPA depuis Fichiers**, **IPA depuis un lien** et **Sources**.

## Utiliser AltLoad

### Éviter l'expiration des apps

Avec l'actualisation automatique activée, AltLoad renouvelle les apps avant leur expiration. Il a besoin que le tunnel soit activé et que votre mot de passe soit enregistré. Une actualisation ne fait en général que remplacer le profil : elle prend quelques secondes et vos données sont conservées. Vous pouvez aussi utiliser **Tout actualiser**, un raccourci, ou AltStore, qui trouve AltLoad comme il trouve un ordinateur.

### Installer sur l'iPhone d'un ami

L'iPhone de votre ami doit être sous iOS 27 avec le mode développeur activé, et sur le même Wi-Fi que le vôtre ou sur votre Partage de connexion.

1. Ouvrez **Outils › Un autre iPhone** et touchez **Jumeler un autre iPhone**.
2. Sur l'autre iPhone, ouvrez **Réglages › Confidentialité et sécurité › Mode développeur** et touchez **Pair with AltLoad**. Saisissez le code affiché par votre iPhone.
3. Connectez-vous avec un identifiant Apple, choisissez un store ou une IPA, puis installez.

### Activer le JIT

Ouvrez **Outils › JIT** et choisissez l'app. Siri, Raccourcis, un raccourci sur l'écran d'accueil et les liens peuvent aussi le faire. Les apps dans LiveContainer fonctionnent également.

### Automatiser avec Raccourcis

AltLoad propose 31 actions. Les principales :

| Pour | Actions |
| :-- | :-- |
| **Apps** | Actualiser toutes les apps, Actualiser l'app, Obtenir les apps, Obtenir les jours restants |
| **Installation** | Installer un store, Installer une IPA, Installer une IPA depuis un lien, Ajouter la source |
| **JIT** | Activer le JIT, Ouvrir l'app avec JIT |
| **Position** | Définir la position, Aller au lieu enregistré, Aller à un lieu, Lire l'itinéraire, Réinitialiser la position |
| **Configuration** | Activer le VPN AltLoad, Le VPN AltLoad est-il activé, Placer le fichier de jumelage, Corriger la connexion à SideStore |

Siri en reconnaît quelques-unes à la voix, comme *"Refresh my apps with AltLoad"* et *"Reset my location with AltLoad"*.

### Ouvrir AltLoad depuis un lien

| Lien | Ce qu'il fait |
| :-- | :-- |
| `altload://install?url=…` | Affiche une IPA à vérifier avant tout téléchargement |
| `altload://source?url=…` | Propose d'ajouter une source |
| `altload://enable-jit?bundle-id=…` | Demande d'activer le JIT pour une app. Les liens `stikjit://enable-jit` fonctionnent aussi |
| `altload://refresh` | Lance une actualisation tout de suite |
| `altload://pair`, `jit`, `location`, `certificates`, `portal`, `app-ids`, `apps` | Ouvre l'outil correspondant |

Encodez en pourcentage l'adresse que vous placez après `url=`.

## Toutes les fonctionnalités

<details>
<summary><img src="docs/assets/icons/install.svg" width="20" align="top" alt=""> <b>Installer</b></summary>
<br>

- **Magasins :** AltStore Classic et Beta, SideStore et SideStore + LiveContainer, stable ou nightly. Aussi Husk, UTM, MeloNX et Madeira
- **Vos propres IPA :** depuis Fichiers, un lien ou le menu de partage d'une autre app. Elles reçoivent d'office la limite de mémoire augmentée
- **Sources :** ajoutez des sources AltStore, ESign, Scarlet et de simples listes d'apps. Les pages d'app ont des captures d'écran, les autorisations, les notes de version et les anciennes versions
- **Actualités :** les publications de vos sources sur une seule page
- **Vérifications avant l'installation :** taille, version, identifiant de bundle et SHA-256 comparés avec la source, et ce que l'app peut demander
- **Historique :** chaque version installée, et un moyen d'y revenir
- **File d'attente :** choisissez plusieurs apps et installez-les l'une après l'autre
- **L'iPhone d'un ami :** jumelez un autre iPhone sous iOS 27 et installez-y un magasin ou votre propre IPA depuis le vôtre
- **Dans la Dynamic Island :** l'avancement d'une installation, et quand elle a besoin de vous. Elle continue pendant que vous utilisez une autre app
- **Signale tout de suite ce qui ne peut pas fonctionner :** une app qui demande un iOS plus récent ou plus d'espace s'arrête avant d'être signée

</details>

<details>
<summary><img src="docs/assets/icons/customize.svg" width="20" align="top" alt=""> <b>Personnaliser</b></summary>
<br>

- **Faites-la vôtre :** changez le nom, l'icône, l'identifiant de bundle, la version, l'Info.plist et les droits d'une IPA, ou forcez Liquid Glass activé ou désactivé
- **Tweaks :** ajoutez des tweaks `.dylib`, `.deb` et `.zip`, des frameworks et des extensions, et retirez les parties dont vous n'avez pas besoin
- **Schémas d'URL :** ajoutez les vôtres pour distinguer deux copies d'une app
- **Voir à l'intérieur :** les fichiers d'une IPA, son Info.plist, ses droits et ses bibliothèques
- **Exporter :** enregistrez l'app modifiée, ou signée, sous forme d'IPA
- **Aussi pour les magasins :** SideStore, AltStore et les autres conservent vos modifications à chaque mise à jour

</details>

<details>
<summary><img src="docs/assets/icons/refresh.svg" width="20" align="top" alt=""> <b>Actualiser</b></summary>
<br>

- **Renouvellement sur place :** un nouveau profil en quelques secondes, sans réinstallation
- **AltLoad aussi :** signé avec votre identifiant Apple, il s'actualise et se met à jour comme n'importe quelle app
- **Actualisation automatique :** renouvelle les apps avant leur expiration et re-signe celles qui ont été révoquées, avec le tunnel activé et le mot de passe enregistré
- **Notes :** écrivez une ligne sur une app, affichée sous son nom
- **Progression pour chaque app** pendant son actualisation, directement dans la liste
- **Ignorez une mise à jour** dont vous ne voulez pas, jusqu'à la suivante
- **Tout actualiser, Tout mettre à jour**, un historique des actualisations et des notifications avant l'expiration d'une app ou lorsqu'une mise à jour est disponible
- **Widgets :** les jours restants à vos apps, sur l'écran d'accueil et l'écran verrouillé. Pour un AltLoad signé avec votre propre identifiant Apple
- **AltServer sur votre iPhone :** AltStore trouve AltLoad comme il trouve un ordinateur

</details>

<details>
<summary><img src="docs/assets/icons/data.svg" width="20" align="top" alt=""> <b>Vos apps et leurs données</b></summary>
<br>

- **Sauvegardes des données d'app :** enregistrez les données d'une app, restaurez-les ou déplacez-les en `.zip`
- **Désactiver et activer :** libérez l'une des 3 places d'un identifiant Apple gratuit et retrouvez l'app plus tard avec ses données
- **Fichiers de jumelage :** placez le fichier de jumelage de cet iPhone dans SideStore, StikDebug et d'autres apps

</details>

<details>
<summary><img src="docs/assets/icons/signing.svg" width="20" align="top" alt=""> <b>Signature et identifiant Apple</b></summary>
<br>

- **Portail développeur :** consultez et gérez certificats, App IDs, appareils, groupes d'apps et profils
- **Plusieurs identifiants Apple et équipes :** chaque app mémorise celui qui l'a signée
- **Vos certificats existants :** signez avec celui de SideStore, AltStore ou d'un outil sur ordinateur au lieu de le révoquer
- **Exportation :** un `.p12` protégé par mot de passe et votre `.mobileprovision`
- **Droits :** capacités par app, avec des préréglages pour les émulateurs et les outils réseau

</details>

<details>
<summary><img src="docs/assets/icons/jit.svg" width="20" align="top" alt=""> <b>JIT, position et Raccourcis</b></summary>
<br>

- **JIT :** depuis Outils, Raccourcis, Siri, l'écran d'accueil ou un lien, `stikjit://` compris. Il suit LiveContainer quand celui-ci se rouvre tout seul. Épinglez vos apps et exécutez des scripts
- **Position :** simulez un lieu, enregistrez des favoris, tracez un itinéraire à plusieurs étapes, mettez-le en pause, choisissez sa fin et lisez des itinéraires issus de fichiers GPX, KML, GeoJSON, CSV et texte. Il peut s'arrêter tout seul après un moment
- **Raccourcis :** actualiser, installer, définir la position, vérifier le VPN, placer les fichiers de jumelage, réparer la connexion de SideStore et plus
- **Liens :** `altload://install?url=…`, `altload://source?url=…`, `altload://refresh`, `altload://portal`, `altload://jit` et plus

</details>

<details>
<summary><img src="docs/assets/icons/help.svg" width="20" align="top" alt=""> <b>Configuration et aide</b></summary>
<br>

- **Jumeler sur l'iPhone :** sous iOS 27, saisissez un code depuis la Dynamic Island. Sans ordinateur
- **Réparer ma connexion :** vérifie internet, le VPN, le jumelage, le Mode développeur, l'identifiant Apple et le serveur anisette, et aide à réparer ce qui ne va pas
- **Journaux en direct :** ce qu'une app écrit pendant son exécution, pour une app ou pour toutes
- **Cet iPhone :** santé de la batterie et cycles de charge, espace libre et redémarrage
- **Sans VPN à la maison :** pour les routeurs configurés pour renvoyer 10.7.0.1 vers l'iPhone
- **Rapports de plantage :** quelles apps ont planté, pourquoi en termes simples, et le rapport à transmettre à leur développeur
- **Aide sur les erreurs et détails de connexion :** ce que signifie une erreur, et ce qu'AltLoad voit sur votre réseau
- **Sans VPN (bêta) :** uniquement pour les fichiers de jumelage créés sur un ordinateur, par exemple avec iloader. AltLoad se connecte alors seul par Wi-Fi ou Partage de connexion. Si vous avez jumelé dans AltLoad lui-même, le VPN reste nécessaire
- **État du serveur :** quels serveurs anisette répondent en ce moment, et à quelle vitesse
- **Apparence :** couleurs et sons d'AltLoad
- **Données mobiles (bêta) :** connectez-vous avec le mode Avion ou deux Raccourcis quand il n'y a pas de Wi-Fi
- **Sauvegarde et restauration :** vos réglages et sources dans un fichier, avec vos mots de passe d'identifiant Apple seulement si vous l'activez, verrouillé par un mot de passe de votre choix. Un fichier de compte séparé et verrouillé transfère vos identifiants Apple vers un autre iPhone
- **Journaux :** copiez un rapport ou ouvrez un ticket GitHub prérempli. Les adresses e-mail sont masquées et les mots de passe ne sont jamais journalisés

</details>

## Votre identifiant Apple et votre vie privée

- **Votre mot de passe ne va qu'à Apple.** Si vous l'enregistrez, il reste dans le Trousseau de cet iPhone
- **Le serveur anisette ne le voit jamais.** Ce serveur fournit seulement les données que demande la connexion Apple
- **AltStore et SideStore peuvent être connectés à votre place,** sur votre iPhone. Désactivez cette option lors de l'installation si vous préférez le faire vous-même
- **Aucune analyse et aucun compte AltLoad.** Les journaux restent sur votre iPhone jusqu'à ce que vous les partagiez, avec les e-mails masqués et les mots de passe jamais écrits
- **Le code est public,** donc chacun peut vérifier tout cela

Cela vaut pour les versions de **altload.org** et de ce dépôt. Personne ne peut le garantir pour une copie provenant d'ailleurs.

## En cas de problème

1. Lancez **Réglages › Réparer ma connexion**. Cela vérifie tout ce dont une installation a besoin et indique comment corriger ce qui ne va pas.
2. Cherchez votre erreur ci-dessous, ou dans le guide complet [Dépannage](docs/TROUBLESHOOTING.md).
3. Toujours bloqué ? Touchez **Copier** dans **Réglages › Journaux**, ou **Copier le journal** sur l'écran d'erreur, puis collez-le dans un [ticket](https://github.com/mirazbakis/AltLoad/issues). Vous pouvez aussi demander sur [Discord](https://discord.gg/KZQFCpcrss).

<details>
<summary><b>« Impossible de se connecter à cet iPhone » ou « Connexion refusée »</b></summary>
<br>

Le tunnel AltLoad doit être activé dans WireGuard, le Mode développeur activé et cet iPhone jumelé dans **Outils › Jumeler**. Autorisez l'accès au réseau local si AltLoad le demande. Désactivez toute autre app VPN ou proxy. Si l'échec persiste, désactivez puis réactivez AltLoad dans WireGuard, ou jumelez à nouveau.
</details>

<details>
<summary><b>« Couldn't open a tunnel to this device »</b></summary>
<br>

Le service de jumelage a répondu, mais la connexion suivante s'est bloquée. Désactivez puis réactivez AltLoad dans WireGuard, attendez quelques secondes et réessayez.
</details>

<details>
<summary><b>La connexion échoue</b></summary>
<br>

Laissez **Réglages › Anisette** sur **Automatique**. Si la connexion échoue toujours, touchez **Réinitialiser les données Anisette** et réessayez quelques minutes plus tard. Si AltLoad indique que le serveur de connexion d'Apple est occupé (503), attendez environ 10 minutes.
</details>

<details>
<summary><b>« Pas assez d'App IDs disponibles »</b></summary>
<br>

Un identifiant Apple gratuit peut créer 10 App IDs par semaine, et chaque extension d'app en nécessite normalement un. Avant d'installer, réglez **Extensions d'app** sur **Conserver, utiliser le profil principal** ou **Supprimer les extensions**.
</details>

<details>
<summary><b>« Limite de certificats atteinte »</b></summary>
<br>

Les identifiants Apple gratuits n'obtiennent que quelques certificats de développement. Si vous avez un certificat de SideStore ou d'un autre outil, touchez **Utiliser un certificat que j'ai** pour signer avec lui sans rien révoquer. Sinon, AltLoad vous demande lequel révoquer. Les apps signées avec celui-ci ailleurs cessent de s'ouvrir jusqu'à ce qu'elles soient à nouveau signées.
</details>

<details>
<summary><b>Un store ne se télécharge pas</b></summary>
<br>

Si toutes les sources d'un store sont indisponibles, obtenez son IPA autrement et utilisez **IPA depuis Fichiers** dans le menu **+** de l'onglet Installer.
</details>

## Documentation

Les guides sont en anglais.

| Guide | Contenu |
| :-- | :-- |
| [FAQ](docs/FAQ.md) | Mots de passe, limites, révocation, et différences avec AltStore et SideStore |
| [Sources](docs/SOURCES.md) | Ajouter des sources, les mises à jour et les champs qu'AltLoad lit |
| [Dépannage](docs/TROUBLESHOOTING.md) | Les erreurs et que faire |
| [Fonctionnement](docs/HOW-IT-WORKS.md) | Jumelage, tunnel, signature et installation, étape par étape |
| [altpair](https://github.com/mirazbakis/AltPair) | Installer AltLoad avec votre identifiant Apple, sans ordinateur |
| [Contribuer](CONTRIBUTING.md) | Compilation, organisation du projet et pull requests |

## Pour les développeurs

Il vous faut Xcode, Rust avec les cibles `aarch64-apple-ios` et `aarch64-apple-ios-sim`, et XcodeGen.

```sh
make test   # Tests Rust pour le cœur et altpair
make ipa    # build/AltLoad.ipa, signé ad hoc comme les versions publiées
make sim    # un build pour le Simulator
```

| Chemin | Contenu |
| :-- | :-- |
| `ios/` | L'app SwiftUI, l'extension Live Activity et les traductions |
| `core/` | Le cœur Rust pour le jumelage, le tunnel vers l'appareil, la connexion, la signature et l'installation |
| `altpair/` | Les outils propres à AltLoad qui l'installent avec votre identifiant Apple, sans ordinateur. Voir son [README](https://github.com/mirazbakis/AltPair) |
| `site/` | La page d'installation sur GitHub Pages |
| `signing/` | Scripts et packs de certificats pour les installations signées |
| `docs/` | Guides, [Fonctionnement](docs/HOW-IT-WORKS.md) et notes de version |

Les tickets et les demandes de modification sont les bienvenus. Lisez [Contribuer](CONTRIBUTING.md) avant d'ouvrir une demande de modification, et signalez les problèmes de sécurité comme décrit dans [SECURITY.md](SECURITY.md).

## Licence

AltLoad est open source sous une licence personnalisée basée sur MIT. Vous pouvez lire son code, le modifier, le compiler pour vous-même et réutiliser des parties dans des projets non commerciaux, avec la mention *"Based on AltLoad by mirazbakis"*. Les versions ne peuvent être distribuées que via ce dépôt et le site officiel. Voir [LICENSE.md](LICENSE.md).

Utiliser AltLoad implique d'accepter les [Conditions d'utilisation](https://altload.org/terms.html). AltLoad n'est affilié ni à Apple ni à aucune app qu'il installe.

Voir [ACKNOWLEDGMENTS.md](ACKNOWLEDGMENTS.md) pour les projets dont AltLoad dépend, et [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) pour les licences.
