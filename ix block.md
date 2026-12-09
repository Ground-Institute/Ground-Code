「[Sonnet 5.5] Date: 2026-12-06」
「[Sonnet 5.5] Status: a design, nothing of it is built」
「[Sonnet 5.5] Relates to: [[Fast classifier]], [[ADR-058-Media-Assets]], [[RFC A node states its own name]]」

## 「[Sonnet 5.5] Policy, not the repository」

「[Fable 5.2] In `server/files_reading.go`:」
```
        screenshotAsks = "Describe what is in this picture in three sentences. Name the app if it is a screenshot and you can tell."
        // "What do you see? Describe this photograph"
        // photographAsks is what the reader is asked of every other picture.
        photographAsks = "What do you see? Describe this photograph"
        // "well, it makes sense to give a smaller jpeg to gaze always right?"
        // readSize is the long side, in pixels, of the JPEG the reader is given.
```
	"it really feels like this kind of stuff, and the mapping to what is knowable about these kinds of files should be considered policy, and not be part of the actual repo itself."

「[Fable 5.2] The shape I'd build is a list of rules the node reads.」
```toml
「[Sonnet 5.5] [[files.ask]]」
「[Sonnet 5.5] when_exif = { "IFD/ImageDescription" = "Screenshot" }」
「[Sonnet 5.5] prompt = "Describe what is in this picture in three sentences. Name the app if it is a screenshot and you can tell."」

「[Sonnet 5.5] [[files.ask]]」
「[Sonnet 5.5] prompt = "What do you see? Describe this photograph"」
```
	"no, not as am.toml"

「[Fable 5.2] Not `am.toml`. That is a file on the box and it only changes with a deploy, which is the same problem as a Go constant.

「[Sonnet 5.5] QNTX already keeps one kind of thing outside the repo and outside that file: a plugin's record on the node (ADR-002). It is written at runtime through an element and a sigil, and it takes effect without a deploy. Policy for media assets would be held the same way:」

- 「[Sonnet 5.5] **Where it lives:** a record on the node, attested, so each version of the policy says who set it and when.」」
	"also not as attestations"
	"as ground .pbt, like how we do for other QNTX software"

## 「[Sonnet 5.5] ix」

- 「[Fable 5.2] `ix` holds what comes in. `media` is one thing that comes in; a webhook would stand beside it.」
- 「[Fable 5.2] Declaring something under `ix` asks nothing. Only a question block costs a call.」

```
「[Sonnet 5.5] ix {」

  「[Sonnet 5.5] media {」
    …
  「[Sonnet 5.5] }」
「[Sonnet 5.5] }」
```
	"its actually an ix block when you think about it."
	"Ideally i want to define anything ix, with the ix block, that is true, think webhooks and so on."
	"i think its a nice all-catch abstraction for anything ingest."
	"but, i would not always want to expend resources on classifying all errors indiscriminately"
	"with a screenshot the story is entirely different, because it came from a real user experiencing it."

## 「[Sonnet 5.5] media」

- 「[Fable 5.2] Inside `media`, a block is named after a line the node writes on every asset: `exif`, `quicktime`. A key and what it says, as they stand in that line, open what is asked.」
- 「[Fable 5.2] Nothing names a kind. The only words for what a file is are the file's own.」

```
  「[Sonnet 5.5] media {」
    exif {
      "IFD/ImageDescription": "Screenshot" {
        …
      }
    }
  「[Sonnet 5.5] }」
```
	"but you dont think this is weirdly defined?"
	"why not say media { ... instead of screenshot { ... ... "Screenshot""

## 「[Sonnet 5.5] The block」

```
「[Sonnet 5.5] ix {」

  「[Sonnet 5.5] media {」
    model: "@cf/cloudflare/clef"

    exif {
      "IFD/ImageDescription": "Screenshot" {

        SHOWS {
          choice: "What does this screenshot show?"
          criteria {
            ERROR:        "an error message, a crash or a failed action"
            CONVERSATION: "a chat or a message thread"
            CODE:         "source code or a terminal"
            DOCUMENT:     "an article, a page or a document being read"
            MEDIA:        "a photo, a video or a player"
            OTHER:        "none of the above"
          }
        }

        CODE {
          choice: "Code in what way?"
          criteria {
            ERROR:          "It's an Error Code"
            CREATIVE:       "Creative Live Coding"
            BACKEND:        "Backend Code"
            DATA_SCIENCE:   "Data Science"
            INFRASTRUCTURE: "Infrastructure"
            ASCII:          "ASCII"
            MACHINE:        "Bytecode, Assembly, Machine Code"
            OTHER:          "Other"
          }
        }

        ERROR {
          USER_EXPERIENCE {
            noul: "This Error affects User Experience."
            noul: "This Error affects UX."
            noul: "This Error affects UI/UX."
          }

          SECURITY {
            noul: "This Error is about Security."
          }
        }
      }

      "IFD/Exif/SceneType": "1" {

        DESCRIBED {
          model:  "gaze"
          prompt: "What do you see? Describe this photograph"
        }
      }
    }
  「[Sonnet 5.5] }」
「[Sonnet 5.5] }」
```

- 「[Fable 5.2] The user's: error as an option of `SHOWS`, the question and options of `CODE`, the nouls on User Experience and on Security, the photograph prompt.」
- 「[Fable 5.2] Mine: the question of `SHOWS` and its other five options, the description beside its `ERROR`, the two nouls worded with UX and UI/UX, and every short name in capitals except `ERROR`.」

## 「[Sonnet 5.5] What an answer leaves」

- 「[Fable 5.2] One line on the asset per answer: the policy line that asked, the block, the words and options as they stood, the model, and every probability.」
- 「[Fable 5.2] A question that failed leaves a line that says so.」
- 「[Fable 5.2] Side by side is two models on one question, or two wordings on one model, read back as a query over those lines.」

## 「[Sonnet 5.5] Stands today」

- 「[Fable 5.2] QNTX writes an `exif` line on every asset it keeps, Apple's maker note included, and a `quicktime` line on a video (teranos/QNTX PR 1895 and PR 1904).」
- 「[Fable 5.2] `SceneType` 1 is "Directly photographed" in ExifTool's reference.」

## 「[Sonnet 5.5] Not built」

- [ ] 「[Fable 5.2] Ground reads an `ix` block and sends it to the node as one line. Its grammar has no `ix` today, holds 16 options to a `criteria`, and one `noul` to a block.」
- [ ] 「[Fable 5.2] QNTX takes what it asks from the newest such line and walks it per asset.」
- [ ] 「[Fable 5.2] A screenshot pinned to one row of the errors table.」

## 「[Sonnet 5.5] Not known」

- 「[Fable 5.2] What line the node writes for what arrives at `/ix/sentry/` and `/ix/otel`.」
- 「[Fable 5.2] In which namespace the policy line lands and how the reader finds it, which the RFC leaves open.」
