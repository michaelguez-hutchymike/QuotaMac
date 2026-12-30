# Quota pour Mac

Un widget indépendant pour suivre le quota hebdomadaire Codex dans la barre des menus de macOS. Interface en français, panneau flottant déplaçable et compte à rebours en heure locale.

**[Télécharger Quota 1.2 pour Mac (DMG)](https://github.com/michaelguez-hutchymike/QuotaMac/releases/download/v1.2/Quota-1.2.dmg)** · [Notes de version](https://github.com/michaelguez-hutchymike/QuotaMac/releases/tag/v1.2)

## Nouveautés de la version 1.2

- Fais glisser la poignée du bas pour ajuster la hauteur du panneau. La flèche du haut permet de passer directement du format compact au format détaillé. Quota mémorise la hauteur.
- Le panneau affiche le fuseau du Mac et suit ses changements. Les notifications utilisent aussi l’heure locale.
- L’heure du prochain reset est indicative. Quand aucun reset n’est prévu, Quota indique l’heure du dernier signalement si elle est disponible.

## Installation

Pour mettre à jour Quota, quitte l’app, remplace la copie existante par celle du DMG dans le même dossier et relance-la.

Pour une première installation, ouvre le DMG, lance Quota et confirme **Installer**. [Guide d’installation et de désinstallation](Installation.txt).

- Mac Intel ou Apple Silicon sous macOS 13 ou plus récent. La compatibilité du client Codex installé peut être plus restrictive.
- [Client Codex](https://developers.openai.com/codex/cli/) connecté à un compte qui expose une limite hebdomadaire. Quota cherche le client dans les emplacements habituels, puis dans les apps Codex et ChatGPT. Le bouton d’installation ouvre le guide officiel. La connexion passe par le client local.
- L’ouverture automatique utilise le service macOS des éléments de connexion. Tu peux la désactiver dans Réglages Système.
- Le DMG de la release v1.2 est signé avec le certificat Developer ID Application de Michael Guez et notarié par Apple. Les compilations locales du script utilisent une signature ad hoc, sans notarisation. [Conseils de sécurité Apple](https://support.apple.com/fr-fr/102445).

## Fonctionnement et confidentialité

Quota lance un processus local Codex en mode app-server et lit la limite de 10 080 minutes toutes les 30 secondes. Le client Codex gère son authentification et ses appels au service. Le widget ne lit pas les conversations et ne stocke pas de mot de passe ni de clé API.

Indépendamment, Quota consulte [ChatGPT Resets](https://chatgptresets.com/fr) au lancement, toutes les deux heures en activité et sur actualisation manuelle. Ce site tiers reçoit une requête web ordinaire, sans le quota ni les identifiants Codex. Son annonce ne garantit pas la remise à zéro du compte. Le format HTML et le protocole Codex peuvent évoluer.

La première lecture réussie sert de référence. Une nouvelle échéance future déclenche une notification lors de sa détection. Les horaires déjà vus et les préférences du panneau restent dans les réglages locaux. En l’absence de bannière système autorisée, une bannière intégrée apparaît pendant 12 secondes. Le Mac doit être éveillé et Quota ouvert pour effectuer les vérifications.

## Compilation

Depuis un Mac avec Xcode et ses outils de ligne de commande, exécute la commande suivante à la racine du dépôt.

```sh
./build.sh
```

Le script fabrique l’icône, compile les deux architectures, signe localement l’app, lance les tests hors ligne et crée puis vérifie `build/Quota.dmg`. L’option `--app` s’arrête avant la création du disque et affiche le chemin de l’application. Pour vérifier manuellement le quota, exécute le binaire de l’app avec `--test`. Ce test utilise la session Codex locale et affiche deux relevés dans le terminal. Ne publie pas ces relevés.

Projet indépendant, sans affiliation avec OpenAI ni ChatGPT Resets.

## Licence

[MIT](LICENSE) © 2026 Michaël Guez.
