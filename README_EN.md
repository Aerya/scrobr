# Scrob Client for iOS

[Français](README.md) | **English**

A **[Scrob](https://github.com/ellite/scrob)** client for **iPhone and iPad**, with an **iOS IPA available in [Releases](https://github.com/Aerya/scrobr/releases)**.

I would like to thank **[driftywinds](https://github.com/driftywinds)** for their work on **[Scrobr](https://github.com/driftywinds/scrobr)**, the original project on which this iOS port is based.

The IPA available in **[Releases](https://github.com/Aerya/scrobr/releases)** must be **sideloaded on iOS** using, for example, SideStore, AltStore Classic or Sideloadly. Keep the widget extension and App Groups when installing.

**The interface is available in English and French.** Choose the language in the app settings, or follow the system language.

**Movie and TV show requests through Seerr or SeerrCatalog, with a compatible Scrob server.** The "Request" button uses the destination enabled on your server. [Scrob Arvio](https://github.com/Aerya/scrob-arvio) provides both connectors; their availability in this fork does not mean they are already included in official Scrob.

## Integrated Scrobr 1.13.5 updates

- The calendar opens on today, keeps past days accessible by scrolling up and counts upcoming items only. Changing the interval or refreshing returns to today.
- The optional Allo 1.2.4 font offers weight, roundness and optical-size controls, a live preview, saved preferences and reset to 400 / 10 / 10. The system font remains available.
- Flutter dependencies and Android workflows include the original project's updates. The iOS port, widget, notifications and Seerr/SeerrCatalog requests are preserved.

## Seerr and SeerrCatalog

- **[Seerr](https://github.com/seerr-team/seerr)**: requests use the linked Seerr account and follow its permissions, quotas and approval rules.
- **[SeerrCatalog](https://github.com/Aerya/Stremio-Seerr-Catalog)**: movies and TV shows are added directly to the linked personal catalog, without Seerr approval. SeerrCatalog is a Seerr connector for Stremio and [Ether-Remix](https://github.com/Remix-Media/Ether-Remix); adding an item does not guarantee immediate source availability.

### Setup for the iOS app

1. In the **Scrob Arvio web interface**, open **Connections → Media Managers** and choose **Seerr** or **SeerrCatalog**.
2. Enter the instance URL and its API key. For SeerrCatalog, find these values in SeerrCatalog's **Settings → Connect to Scrob** section.
3. Click **Test and retrieve**, link your Scrob account to the destination account, then enable and save the connector. Only one destination can be active; disable and save the other one first if necessary.
4. In Scrobr on iPhone or iPad, connected to that server, open a movie or TV show and tap **Request**. The server must allow requests for that account.

API keys stay on the server: no Seerr or SeerrCatalog key needs to be entered in the app. The destination is selected on the server, not separately for each request in the app. The direct SeerrCatalog connector adds entire TV shows and requires a TMDB ID. Setting up the catalog in Stremio or Ether-Remix is a separate step.

See the [Scrob Arvio connector guide](https://github.com/Aerya/scrob-arvio#readme) and [SeerrCatalog documentation](https://github.com/Aerya/Stremio-Seerr-Catalog/blob/main/README.en.md).

For an introduction to the project, its features and documentation, see the **[original README](https://github.com/driftywinds/scrobr/blob/main/README.md)**.

Distributed under the **[AGPL-3.0 license](LICENSE)**. The original developer's credits are preserved.

## Requesting content

The "Request" button on a movie page, with the destination configured on the server.

<p align="center">
  <img src="docs/screenshots/ios/request-content-en.png" width="310" alt="Request button on a movie page">
</p>

## iPhone screenshots

<p align="center">
  <img src="docs/screenshots/ios/accueil.png" width="230" alt="Home and TV show tracking on iPhone">
  <img src="docs/screenshots/ios/exploration.png" width="230" alt="Movie discovery on iPhone">
</p>
<p align="center">
  <img src="docs/screenshots/ios/fiche-film.png" width="230" alt="Movie details on iPhone">
  <img src="docs/screenshots/ios/reglages.png" width="230" alt="Scrobr settings on iPhone">
</p>
