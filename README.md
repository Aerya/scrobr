# Client Scrob pour iOS

**Français** | [English](README_EN.md)

Client pour **[Scrob](https://github.com/ellite/scrob)** sur **iPhone et iPad**, avec un **IPA iOS à télécharger dans les [Releases](https://github.com/Aerya/scrobr/releases)**.

Je remercie **[driftywinds](https://github.com/driftywinds)** pour son travail sur **[Scrobr](https://github.com/driftywinds/scrobr)**, le projet original sur lequel repose ce portage iOS.

L’IPA disponible dans les **[Releases](https://github.com/Aerya/scrobr/releases)** doit être **sideloadé sur iOS** avec par exemples SideStore, AltStore Classic ou Sideloadly. Conservez l’extension widget et les App Groups lors de l’installation.

**Interface disponible en français et en anglais.** Choisissez la langue dans les paramètres de l’application, ou utilisez la langue du système.

**Demandes de films et de séries via Seerr ou SeerrCatalog, avec un serveur Scrob compatible.** Le bouton "Demander" utilise la destination activée sur votre serveur. [Scrob Arvio](https://github.com/Aerya/scrob-arvio) propose les deux connecteurs ; leur présence dans ce fork ne signifie pas qu'ils sont déjà disponibles dans Scrob officiel.

## Nouveautés intégrées de Scrobr 1.13.5

- Le calendrier s'ouvre sur aujourd'hui, conserve les jours passés en remontant et compte uniquement les éléments à venir. Un changement de période ou une actualisation ramène à aujourd'hui.
- La police optionnelle Allo 1.2.4 propose des réglages de graisse, d'arrondi et de taille optique, avec aperçu immédiat, mémorisation et réinitialisation aux valeurs 400 / 10 / 10. La police système reste disponible.
- Les dépendances Flutter et les workflows Android reprennent les mises à jour du projet original. Le portage iOS, le widget, les notifications et les demandes Seerr/SeerrCatalog sont conservés.

## Seerr et SeerrCatalog

- **[Seerr](https://github.com/seerr-team/seerr)** : les demandes utilisent le compte Seerr associé et respectent ses permissions, quotas et validations.
- **[SeerrCatalog](https://github.com/Aerya/Stremio-Seerr-Catalog)** : les films et séries sont ajoutés directement au catalogue personnel associé, sans passer par les validations de Seerr. SeerrCatalog est un connecteur Seerr pour Stremio et [Ether-Remix](https://github.com/Remix-Media/Ether-Remix) ; un ajout au catalogue ne garantit pas la disponibilité immédiate des sources.

### Configuration pour l'application iOS

1. Dans l'interface web de **Scrob Arvio**, ouvrez **Connexions → Gestionnaires de médias** et choisissez **Seerr** ou **SeerrCatalog**.
2. Saisissez l'adresse de l'instance et sa clé API. Pour SeerrCatalog, récupérez ces valeurs dans **Paramètres → Connexion à Scrob** de SeerrCatalog.
3. Cliquez sur **Tester et récupérer**, associez votre compte Scrob au compte de la destination, puis activez le connecteur et enregistrez. Une seule destination peut être active ; désactivez et enregistrez l'autre au préalable si nécessaire.
4. Dans Scrobr sur iPhone ou iPad, connecté à ce serveur, ouvrez la fiche d'un film ou d'une série et utilisez **Demander**. Le serveur doit autoriser les demandes pour ce compte.

Les clés API restent sur le serveur : aucune clé Seerr ou SeerrCatalog n'est à saisir dans l'application. La destination se choisit côté serveur, pas pour chaque demande dans l'application. Le connecteur direct SeerrCatalog ajoute les séries entières et nécessite un identifiant TMDB. La configuration du catalogue dans Stremio ou Ether-Remix reste une étape séparée.

Consultez le [guide des connecteurs de Scrob Arvio](https://github.com/Aerya/scrob-arvio#readme) et la [documentation SeerrCatalog](https://github.com/Aerya/Stremio-Seerr-Catalog#readme).

Pour la présentation du projet, ses fonctionnalités et sa documentation, consultez le **[README original](https://github.com/driftywinds/scrobr/blob/main/README.md)**.

Projet distribué sous licence **[AGPL-3.0](LICENSE)**. Les crédits du développeur original sont conservés.

## Demander un contenu

Le bouton "Demander" sur une fiche de film, avec la destination configurée côté serveur.

<p align="center">
  <img src="docs/screenshots/ios/demande-contenu-fr.png" width="310" alt="Bouton Demander sur une fiche de film">
</p>

## Captures sur iPhone

<p align="center">
  <img src="docs/screenshots/ios/accueil.png" width="230" alt="Accueil et suivi des séries sur iPhone">
  <img src="docs/screenshots/ios/exploration.png" width="230" alt="Exploration des films sur iPhone">
</p>
<p align="center">
  <img src="docs/screenshots/ios/fiche-film.png" width="230" alt="Fiche détaillée d’un film sur iPhone">
  <img src="docs/screenshots/ios/reglages.png" width="230" alt="Réglages de Scrobr sur iPhone">
</p>
