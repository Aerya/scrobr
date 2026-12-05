# Scrobr sur iOS

Portage du client [Scrobr de driftywinds](https://github.com/driftywinds/scrobr), conservé sous [AGPL-3.0](LICENSE). Le code Android et ses workflows de publication restent présents.

## Installation

Télécharger `Scrobr.ipa` dans les [Releases du fork](https://github.com/Aerya/scrobr/releases) et l'importer dans AltStore Classic, SideStore ou Sideloadly. L'IPA ARM64 est fourni sans signature Apple : l'outil d'installation le signe avec votre identifiant Apple. Aucun abonnement Apple Developer payant n'est nécessaire. Les limites de signature gratuite et le renouvellement sont gérés par cet outil. iOS 15 minimum ; un serveur Scrob reste nécessaire.

Source de mises à jour, publiée uniquement après la première compilation validée :

`https://raw.githubusercontent.com/Aerya/scrobr/altstore/altstore.json`

Conserver l'extension de widget pendant l'installation. Elle utilise un App Group partagé dont le nom peut être réécrit par le logiciel de signature ; le portage résout le groupe déclaré par AltStore/SideStore ou par le profil de provisioning. Un message explicite est affiché si le groupe est inaccessible. L'extension consomme un App ID supplémentaire avec un compte gratuit. Le calendrier du widget se met à jour à l'ouverture de l'application et lors des actualisations autorisées par iOS, même sans activer les notifications.

La source contient la version, le numéro de build, la taille et l'URL de l'IPA réellement compilé. Elle concerne AltStore Classic et SideStore, pas la distribution AltStore PAL.

## Plateformes

| Fonction | iOS |
| --- | --- |
| Navigation, recherche, suivi, listes, profils, administration et imports | Code Flutter partagé avec Android |
| Connexion persistante | Keychain, accessible après le premier déverrouillage, sans identifiants stockés dans le groupe du widget |
| QR, recherche vocale | Plugins iOS existants ; caméra, microphone et reconnaissance vocale demandés à l'usage |
| Serveur local HTTP/HTTPS | Permission réseau local ; HTTP conservé pour les serveurs personnels, validation TLS inchangée |
| Export et partage | Feuille de partage native, avec ancrage pour iPad |
| Sauvegarde manuelle | Sélecteur de dossier Fichiers, accès persistant par bookmark, écriture coordonnée, rétention |
| Sauvegardes planifiées | BGProcessingTask ; iOS décide de l'heure effective, sans garantie après fermeture forcée |
| Notifications et laboratoire de tests | UserNotifications ; les 60 prochaines alertes et quatre emplacements de test, rechargés à l'ouverture et lors des tâches autorisées par iOS |
| Horaires TVmaze | Recherche publique avec cache, sans transmettre les identifiants Scrob ; repli sur la date en cas d'échec |
| Liens vers un titre | `scrobr://movie/603` ou `scrobr://show/1399`. Les liens HTTPS universels nécessitent une association du domaine et ne sont pas déclarés |
| Widget de calendrier | WidgetKit petit, moyen et grand ; prochaines sorties, lien vers les fiches et instantané sans identifiants de connexion |

Le système peut retarder le travail en arrière-plan et modifier la présentation des notifications selon les permissions, les modes de concentration et l'économie d'énergie. Ouvrir régulièrement l'application renouvelle le calendrier planifié. Les tests de simulateur ne valident pas à eux seuls la caméra, la dictée, la signature gratuite ou la planification réelle sur iPhone.

## Compilation et versions

Le workflow `iOS` utilise Flutter 3.50.0 sur macOS. Il analyse le code, exécute les tests Flutter, compile l'application ARM64 sans signature, crée `Payload/Runner.app` dans l'IPA, vérifie l'architecture et exécute les tests natifs sur simulateur.

- Push/PR sur `main` : compilation et artefacts, sans release.
- Actions > iOS > Run workflow : compilation manuelle ; choisir un tag existant pour republier sa release.
- Tag `ios-vX.Y.Z` ou `vX.Y.Z` : publication de l'IPA, SHA-256, archive des sources et JSON. `ios-v*` évite de relancer les publications APK amont.
- Aucun certificat Apple, profil de provisioning ou secret de signature iOS n'est utilisé en CI. Après compilation sans signature, une signature ad hoc préserve les entitlements App Groups pour AltStore/SideStore/Sideloadly ; elle ne permet pas l'installation directe et doit être remplacée par l'outil de sideloading.

## Synchronisation

GitHub est la source de travail. Forgejo en est un miroir en lecture seule : ne pas développer directement dans cette copie.

Le workflow hebdomadaire ou manuel `Proposer les mises à jour upstream` actualise uniquement `sync/upstream` et propose une PR vers `main`. Il ne fusionne jamais la PR, ne réinitialise pas `main` et ne modifie pas les tags. Après revue, conserver les adaptations iOS lors de la résolution des conflits et relancer Android/iOS. GitHub doit autoriser la création de PR par Actions.
