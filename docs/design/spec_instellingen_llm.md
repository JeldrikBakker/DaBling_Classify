# Classification Workbench — specificatie Instellingen: LLM-verbinding en modelkeuze

Bereikbaar vanaf elk scherm (tandwiel), maar inhoudelijk hoort het bij het project: elke run legt vast met welke provider en welk model hij draaide.

## Providers

Eén provider-interface, drie implementaties:

| Provider | Endpoint | Gebruik | Data verlaat het instituut? |
|---|---|---|---|
| **OpenAI API** | `api.openai.com` (OpenAI-compatibel) | eerste versie, publieke data | **ja** |
| **Ollama lokaal** | `localhost:11434` (native `/api/chat` voor `think: false` en JSON-schema; `/v1` als fallback) | ontwikkeling, gevoelige data | nee |
| **SSPCloud llm.lab** | OpenAI-compatibel endpoint (vLLM) | doelomgeving | binnen de SSPCloud |

Elk project krijgt een vlag **"data mag naar een externe provider: ja/nee"** (scherm 1). Staat hij op nee, dan weigert de werkbank een externe provider voor dat project, ongeacht de instellingen. Dit is een harde regel, geen waarschuwing.

## API-sleutel

Drie manieren, in deze voorrangsvolgorde:
1. **omgevingsvariabele** (bijv. `OPENAI_API_KEY`) — de standaard voor scripts en voor de SSPCloud;
2. **config-yaml** via een verwijzing naar de omgevingsvariabele (`api_key_env: OPENAI_API_KEY`), nooit de sleutel zelf in een gecommit bestand;
3. **invoer in het dashboard**: een wachtwoordveld; de sleutel wordt bewaard in de besturingssysteem-sleutelbos (keyring) of alleen voor de sessie, naar keuze — nooit in een projectbestand, nooit in een run-map, nooit in een log.

Het scherm toont alleen of er een sleutel is en uit welke bron, nooit de sleutel.

## Modelkeuze

- De **modellijst wordt opgevraagd** bij de provider (`/v1/models` bij OpenAI-compatibele endpoints, `/api/tags` bij Ollama); niets hardgecodeerd. Verandert het aanbod, dan verandert de lijst.
- Twee pickers: **chat/instructiemodel** (verrijking, RAG, LLM-beoordelaar) en **embeddingmodel**, met per model wat de provider erover meldt (contextlengte, eigenaar/datum waar beschikbaar).
- **Test verbinding**: één kleine aanroep; rapporteert bereikbaarheid, latentie, en of JSON-schema-output en een vaste seed ondersteund worden.
- **Doorvoermeting**: honderd teksten uit het project door het gekozen model, met seconden per tekst, tokens en — bij een betaalde provider — de geschatte kosten per 1.000 teksten. Dit is het getal dat scherm 2 en 4 gebruiken voor "kosten vóór de klik".
- Instellingen per model: temperatuur (standaard 0), seed, maximale uitvoer, contextlengte; JSON-schema altijd aan; bij Ollama `think: false`.

## Reproduceerbaarheid bij gehoste modellen

Gehoste modellen veranderen en verdwijnen. Daarom per aanroep opgeslagen: provider, exacte model-id, en de modelvingerafdruk die de provider teruggeeft (`system_fingerprint` of digest). Het rapport vermeldt bij externe modellen dat exacte herhaling niet gegarandeerd is en dat de cache de enige garantie is. De cache werkt per provider en model; een modelwissel is een nieuwe laag, geen stille wijziging.

## i18n

Interface-taal (Engels standaard; Nederlands, Duits; uitbreidbaar via vertaaltabellen) staat hier, los van de data-taal per project.
