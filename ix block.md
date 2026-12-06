Date: 2026-12-06
Status: a design, nothing of it is built
Relates to: [[Clef]], [[Jev]], [[ADR-058-Media-Assets]], [[RFC A node states its own name]]

## Policy, not the repository

「[Fable 5.2] I had written two prompts into QNTX's source, one for a screenshot and one for a photograph, with the EXIF rule that tells them apart.」
	"it really feels like this kind of stuff, and the mapping to what is knowable about these kinds of files should be considered policy, and not be part of the actual repo itself."

「[Fable 5.2] I proposed the node's `am.toml` for it, and then attestations written by hand.」
	"as ground .pbt, like how we do for other QNTX software"

## A fast classifier

「[Fable 5.2] I drew a block in which `DESCRIBED`, a prompt, and `SHOWS`, a choice, stood beside each other as the same kind of thing, each with a model.」
	"your pbt suggestion is better but is still not taking into account that a fast classifier is different from a normal prompt"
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

「[Fable 5.2] I drew `SHOWS`, and under it `ERROR` with an idea to a block.」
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

「[Fable 5.2] I had said that what was asked for is a tree of fixed questions, where an answer decides the next question and every answer is kept.」
	"its actually an ix block when you think about it."

「[Fable 5.2] I drew `ix { screenshot { … } }` and said the `ERROR` ideas could be asked of a screenshot with a picture, or of an error that arrives at `/ix/sentry/` with its text.」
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
