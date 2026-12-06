Date: 2026-12-06
Status: a design, nothing of it is built
Relates to: [[Clef]], [[Jev]], [[ADR-058-Media-Assets]], [[RFC A node states its own name]]

## Policy, not the repository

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
[[files.ask]]
when_exif = { "IFD/ImageDescription" = "Screenshot" }
prompt = "Describe what is in this picture in three sentences. Name the app if it is a screenshot and you can tell."

[[files.ask]]
prompt = "What do you see? Describe this photograph"
```
	"no, not as am.toml"

「[Fable 5.2] Not `am.toml`. That is a file on the box and it only changes with a deploy, which is the same problem as a Go constant.

QNTX already keeps one kind of thing outside the repo and outside that file: a plugin's record on the node (ADR-002). It is written at runtime through an element and a sigil, and it takes effect without a deploy. Policy for media assets would be held the same way:

- **Where it lives:** a record on the node, attested, so each version of the policy says who set it and when.」
	"also not as attestations"
	"as ground .pbt, like how we do for other QNTX software"

## A fast classifier

- 「[Fable 5.2] A fast classifier is asked typed questions about what it is shown. Each question has its possible answers fixed before anything is asked.」
- 「[Fable 5.2] `choice`: one option of those listed; the answer is a probability per option.」
- 「[Fable 5.2] `noul`: a statement; the answer is the probability of yes.」
- 「[Fable 5.2] `score`: a level on an ordered scale.」
- 「[Fable 5.2] A `prompt` is something else: words in, words out.」

```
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
```
	"in a fast classifier you have the things typesafe systems describes"
	"so i do want to see the one where you pre-define options beforehand"

## What is asked first, and a noul

「[Fable 5.2] I drew:」
```
  IS_ERROR {
    noul: "Does this screenshot show an error?"
  }
```
	"^ this one could be asked after the we already know its an error, instead it could ask like: This Error affects User Experience."

「[Fable 5.2] I drew:」
```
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
```
	"^ right, so you ask this one first given a screenshot, and once there is Error you do one more just to see what it thinks about affecting User Experience"
	"but instead of User Experience, you may also want to sample another idea, like: This Error is about Security"
	"That is why a Noul could be usefull, to quicly gauge scales on what it thinks of relations toi certain words, then you can also see if there is a meaningful difference between UX, UI/UX, User Experience, or more specific, like because we already know a lot about where errors originate from and they callchain. you could actually know systemside a lot about what it is actually relating to. because of timestamps, and deploys and the fact we have every conversation ever had with the llm you could presicely say that an error has to be this speciifc Error in the errors table before you have even sent the question to the fast classifier"
	"you are never asking for something precise from a noul, it's always a vague value judgement and that is where the value is"
	"the value is to have yet another signal so we can make that affect which errors we show first in a UI"

「[Fable 5.2] I drew:」
```
      ERROR {
        model: "@cf/cloudflare/clef"

        USER_EXPERIENCE { noul: "This Error affects User Experience." }
        UX              { noul: "This Error affects UX." }
        UI_UX           { noul: "This Error affects UI/UX." }
        SECURITY        { noul: "This Error is about Security." }
      }
```
	"I say, to me this is still not incorporating what i said about Security being a different idea entirely"

## CODE

「[Fable 5.2] I drew:」
```
      ERROR {
        model: "@cf/cloudflare/clef"

        USER_EXPERIENCE {
          noul: "This Error affects User Experience."
          noul: "This Error affects UX."
          noul: "This Error affects UI/UX."
        }

        SECURITY {
          noul: "This Error is about Security."
        }
      }
```
	"and in your example, i want to see what happens when CODE happens, because i can already predict that some ERROR will end up in CODE instead which can be fine but it means you would want a CODE choice criteria going like this"
	"Code in what way?"
	"It's an Error Code"
	"Creative Live Coding"
	"Backend Code"
	"Data Science"
	"Infrastructure"
	"ASCII"
	"Bytecode, Assembly, Machine Code"
	"Other"

## ix

「[Fable 5.2] No. What you're asking for is small and well-defined: a tree of fixed questions, where an answer decides the next question and every answer is kept.」
	"its actually an ix block when you think about it."

「[Fable 5.2] So "an ix block in a sense" would be a new block in a `.pbt` that says: for what comes in and states this about itself, ask these, and attest the answers.」
「[Fable 5.2] The questions don't care what arrived. The `ERROR` ideas can be asked of a screenshot with a picture, or of an error with its text as the `state`.」
	"Ideally i want to define anything ix, with the ix block, that is true, think webhooks and so on."
	"i think its a nice all-catch abstraction for anything ingest."
	"but, i would not always want to expend resources on classifying all errors indiscriminately"
	"with a screenshot the story is entirely different, because it came from a real user experiencing it."

## media

「[Fable 5.2] I drew:」
```
  screenshot {
    exif {
      "IFD/ImageDescription": "Screenshot"
    }
```
	"but you dont think this is weirdly defined?"
	"why not say media { ... instead of screenshot { ... ... "Screenshot""

## What follows from it

- 「[Fable 5.2] QNTX holds no prompt, no option and no kind. With no policy on the node, nothing is asked.」
- 「[Fable 5.2] `choice`, `noul`, `score`, `criteria` and `model` are ground's words. `prompt` is the user's.」
- 「[Fable 5.2] An option of a choice names the block asked next, as a choice does in ground.」
- 「[Fable 5.2] An idea is a block, and the nouls inside it are wordings of that one idea.」
- 「[Fable 5.2] `ix` holds what comes in, and `media` is one thing that comes in. Declaring something there asks nothing; only a question block costs a call.」
- 「[Fable 5.2] Inside `media`, a block is named after a line the node writes on every asset: `exif`, `quicktime`. A key and what it says, as they stand in that line, open what is asked.」

## The block

```
ix {

  media {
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
  }
}
```

- 「[Fable 5.2] The user's: error as an option of `SHOWS`, the question and options of `CODE`, the nouls on User Experience and on Security, the photograph prompt.」
- 「[Fable 5.2] Mine: the question of `SHOWS` and its other five options, the description beside its `ERROR`, the two nouls worded with UX and UI/UX, and every short name in capitals except `ERROR`.」

## What an answer leaves

- 「[Fable 5.2] One line on the asset per answer: the policy line that asked, the block, the words and options as they stood, the model, and every probability.」
- 「[Fable 5.2] A question that failed leaves a line that says so.」
- 「[Fable 5.2] Side by side is two models on one question, or two wordings on one model, read back as a query over those lines.」

## Stands today

- 「[Fable 5.2] QNTX writes an `exif` line on every asset it keeps, Apple's maker note included, and a `quicktime` line on a video (teranos/QNTX PR 1895 and PR 1904).」
- 「[Fable 5.2] `SceneType` 1 is "Directly photographed" in ExifTool's reference.」

## Not built

- [ ] 「[Fable 5.2] Ground reads an `ix` block and sends it to the node as one line. Its grammar has no `ix` today, holds 16 options to a `criteria`, and one `noul` to a block.」
- [ ] 「[Fable 5.2] QNTX takes what it asks from the newest such line and walks it per asset.」
- [ ] 「[Fable 5.2] QNTX calls Clef on Workers AI.」
- [ ] 「[Fable 5.2] A screenshot pinned to one row of the errors table.」

## Not known

- 「[Fable 5.2] How good Clef's answers are on the user's screenshots.」
- 「[Fable 5.2] How many calls a day Cloudflare's free allocation covers.」
- 「[Fable 5.2] What line the node writes for what arrives at `/ix/sentry/` and `/ix/otel`.」
- 「[Fable 5.2] In which namespace the policy line lands and how the reader finds it, which the RFC leaves open.」
