# Maintenance prédictive – Diagnostic de défauts de roulements embarqué sur STM32

Chaîne complète de diagnostic des défauts de roulements, de l'analyse des signaux vibratoires jusqu'à l'exécution d'un modèle d'apprentissage automatique sur microcontrôleur. Une forêt aléatoire entraînée en Python est compressée, convertie en code C et déployée sur une carte NUCLEO-G431RB, où elle classe un segment de signal en **31,7 µs** tout en occupant **20 % de la mémoire Flash**.

Le point central du projet est la **fidélité du portage** : le modèle embarqué reproduit exactement, segment par segment, les décisions du modèle de référence (100 % de concordance sur 1 710 segments de test).

> Stage d'ingénieur réalisé au **PowerLab ACTIA**, hébergé à l'École Nationale d'Ingénieurs de Tunis (ENIT), cycle ingénieur Génie Électrique.

---

## 1. Principe de fonctionnement

```text
Signal vibratoire ──> Fenêtrage ──> Filtrage / Enveloppe ──> Extraction de
   (MFPT, Paderborn)                   (kurtogramme)        10 caractéristiques
                                                                    │
                                                                    v
                                                          Forêt aléatoire (Python)
                                                                    │
                                                        compression + micromlgen
                                                                    │
                                                                    v
   PC ──[ UART 115200 : 0xAA + 10 float32 ]──> STM32G431RB ──> classe prédite
      <──────────[ "classe;cycles" ]──────────               (20 arbres, prof. 6)
```

1. **Prétraitement** — les signaux sont découpés en fenêtres glissantes, filtrés, et normalisés.
2. **Analyse** — le défaut de bague intérieure se lit directement sur le spectre d'enveloppe ; celui de bague extérieure exige une sélection préalable de bande fréquentielle par kurtogramme.
3. **Caractéristiques** — dix descripteurs temporels et fréquentiels sont extraits puis sélectionnés par information mutuelle et importance de Gini.
4. **Classification** — une forêt aléatoire distingue trois classes : bague intérieure, bague extérieure, roulement sain.
5. **Embarqué** — le modèle réduit est converti en C et exécuté sur le microcontrôleur, qui reçoit les caractéristiques par liaison série et renvoie la classe prédite avec son temps de calcul.

---

## 2. Matériel

| Élément | Rôle |
| --- | --- |
| Carte NUCLEO-G431RB (STM32G431RB, Cortex-M4 + FPU, 170 MHz) | Exécution du modèle embarqué |
| 128 Ko Flash / 32 Ko RAM | Contrainte de dimensionnement du modèle |
| Sonde ST-LINK intégrée | Programmation, débogage et port série virtuel |
| Câble USB unique | Alimentation et liaison PC |

Aucun câblage supplémentaire n'est nécessaire : la carte apparaît sur le PC comme un port série virtuel. La configuration des broches est définie dans le fichier `.ioc` (ouvrable avec STM32CubeMX / STM32CubeIDE).

---

## 3. Données

| Dataset | Apport |
| --- | --- |
| **MFPT** (Rolling Element Bearing Fault Diagnosis) | Défauts artificiels maîtrisés, géométrie et fréquences caractéristiques connues |
| **Université de Paderborn** | Défauts réels générés par usure accélérée, sept voies de mesure dont vibration et courants de phase |

Trois classes sont considérées : `InnerRaceFault`, `OuterRaceFault`, `baseline`. Le jeu de test indépendant compte 1 710 segments.

---

## 4. Architecture logicielle

```text
Core/
├── Inc/                    en-têtes
├── Src/
│   ├── main.c              initialisation, boucle de réception / inférence
│   ├── model.h             forêt aléatoire générée par micromlgen (20 arbres)
│   └── model_wrapper.cpp   interface extern "C" entre le modèle C++ et main.c
└── Startup/                code de démarrage
Drivers/                    HAL et CMSIS STM32G4 (générés par STM32CubeMX)
```

### Configuration du microcontrôleur

| Élément | Réglage |
| --- | --- |
| Horloge système | HSI 16 MHz + PLL → 170 MHz |
| Liaison série | LPUART1, 115200 bauds, 8N1 |
| Broches | PA2 (TX) / PA3 (RX), reliées au port série virtuel du ST-LINK |
| Mesure du temps | Compteur de cycles DWT du Cortex-M4 |

### Protocole de communication

| Sens | Contenu | Format |
| --- | --- | --- |
| PC → carte | Octet de synchronisation | 1 octet, `0xAA` |
| PC → carte | 10 caractéristiques | 10 `float32`, 40 octets |
| Carte → PC | Classe prédite et durée | Texte `classe;cycles\n` |

Les caractéristiques transitent en binaire pour éviter toute conversion sur le microcontrôleur et garantir des valeurs identiques à celles du modèle Python. L'octet de synchronisation permet à la carte de se recaler si un octet est perdu.

### Ordre des caractéristiques

L'ordre est figé et identique dans le code d'entraînement, le programme embarqué et le script de test — le modèle lit ses entrées par position :

```text
kurtosis, std, max, band_energy_2, spectral_energy,
peak_to_peak, shape_factor, band_energy_1, rms, min
```

Un contrôle automatique compare cet ordre à celui enregistré lors de l'entraînement et interrompt le traitement en cas de désaccord.

---

## 5. Résultats

| Indicateur | Valeur |
| --- | --- |
| Accuracy sur la carte | **91,58 %** |
| Concordance carte / vote dur recalculé en Python | **100,00 %** (1 710 / 1 710) |
| Concordance carte / scikit-learn (vote doux) | 99,42 % |
| Temps d'inférence moyen | 31,7 µs (~5 400 cycles) |
| Temps d'inférence maximal | 48,5 µs (~8 200 cycles) |
| Mémoire Flash | 26,0 Ko / 128 Ko (20,3 %) |
| Mémoire vive | 2,2 Ko / 32 Ko (6,8 %) |

Un segment de 2 048 échantillons représente 21 ms d'enregistrement : le classifieur est plus de quatre cents fois plus rapide que le temps réel.

### Compression du modèle

| Arbres | Profondeur max. | Taille (objet Python) | Accuracy |
| --- | --- | --- | --- |
| 100 | 10 | 280,5 Ko | 92,28 % |
| 50 | 8 | 143,1 Ko | 92,28 % |
| 30 | 7 | 76,2 Ko | 92,22 % |
| **20** | **6** | **50,4 Ko** | **92,22 %** |
| 15 | 5 | 33,3 Ko | 92,16 % |
| 10 | 5 | 23,3 Ko | 92,05 % |

La précision varie de moins d'un quart de point entre 100 et 10 arbres alors que la taille est divisée par douze. La configuration à 20 arbres a été retenue pour conserver une marge mémoire confortable.

---

## 6. Compilation et programmation

**Prérequis :** STM32CubeIDE (inclut STM32CubeMX, la chaîne `arm-none-eabi` et STM32CubeProgrammer).

```bash
git clone https://github.com/<utilisateur>/<nom-du-depot>.git
```

1. `File > Open Projects from File System…` et sélectionner le dossier cloné.
2. Compiler : `Project > Build All` (**Ctrl+B**).
3. Programmer la carte : `Run > Run As > STM32 C/C++ Application` (ST-LINK).
4. Vérifier la liaison : ouvrir un terminal série à 115200 bauds sur le port COM de la carte ; le message `READY` doit apparaître au démarrage.

Le projet est configuré en **C++** : le modèle généré par micromlgen est en C++, et la fonction d'interface déclarée `extern "C"` assure la liaison avec le code C produit par STM32CubeMX.

---

## 7. Difficultés rencontrées

| Problème | Cause | Solution |
| --- | --- | --- |
| Aucune donnée sur le port série | LPUART1 sur PC0/PC1, non reliées au ST-LINK | Réaffectation sur PA2/PA3 |
| Débit incohérent | Vitesse non standard (209700 bauds) | 115200 bauds des deux côtés |
| Fonction du modèle introuvable à l'édition de liens | Modèle en C++, projet en C | Projet converti en C++ + `extern "C"` |
| `uint8_t` inconnu à la compilation | En-tête manquant dans le code généré | `#include <stdint.h>` dans `model.h` |
| Concordance limitée à 98,95 % | Ordre des caractéristiques variable entre deux exécutions (`set` Python) | Ordre figé explicitement et vérifié |
| Écart résiduel avec scikit-learn | Vote doux côté Python, vote dur côté embarqué | Comparaison au vote dur recalculé |

Le problème d'ordre des caractéristiques ne provoquait aucune erreur visible : les deux modèles affichaient environ 91 % de précision. Seule une comparaison segment par segment l'a révélé — un déploiement embarqué ne peut donc pas être validé sur la seule précision globale.

---

## 8. Limites et perspectives

- Les dix caractéristiques sont actuellement calculées sur le PC ; un système autonome devrait les extraire directement sur la carte à partir d'un accéléromètre.
- La confusion entre bague intérieure et bague extérieure persiste dans tous les modèles et reste la principale marge de progression.
- La compression introduit 11 faux négatifs sur les défauts de bague extérieure (contre 1 avec la forêt complète) : à réduire en priorité pour une version industrielle.

---

## 9. Compétences mises en œuvre

- Analyse vibratoire : enveloppe, kurtosis spectral, kurtogramme, sélection de bande de démodulation
- Extraction et sélection de caractéristiques (information mutuelle, importance de Gini)
- Apprentissage automatique (forêt aléatoire, SVM) et apprentissage profond (CNN sur images GAF)
- Compression et portage d'un modèle vers un microcontrôleur à ressources limitées
- Programmation embarquée STM32 : UART, compteur de cycles DWT, interfaçage C / C++
- Protocole de validation d'un portage embarqué, prédiction par prédiction

---

## 10. Auteur

**Hela Hamouda** — élève ingénieure en Génie Électrique, ENIT
Stage encadré par **Sofiane Sayahi**, PowerLab ACTIA
Année universitaire 2025/2026
