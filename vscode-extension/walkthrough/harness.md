## Work with an AI assistant

A **harness** packages an AI coding assistant with the instructions and tools for
a job. TermQ runs them with [ynh](https://github.com/eyelock/ynh), which you
install separately. Cards work without it.

On a harness card:

- **Open** carries on where you left off, if the card is set to resume and the
  assistant supports it.
- **Expand** the card to start a **focus** (a ready-made task) or a **profile**.
- **Launch…** lets you choose everything for one run, without changing the card.

With ynh 0.18.0 or later, a harness already running through ynh is noticed
before a second one starts.
