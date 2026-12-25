# Security

## Where to report

- **A bug in Poppler** (a crash or memory error on some PDF file): report it to Poppler,
  at <https://gitlab.freedesktop.org/poppler/poppler/-/issues>. We build it unchanged, so
  it is fixed there, not here. Mark the issue confidential if it looks exploitable.
- **A problem in this build** (the recipe, the image, the packages, the release process):
  use "Report a vulnerability" under the Security tab of this repository. Please do not
  open a public issue for it.

## Rebuilds

We would like to publish a rebuild within a few days of a fixed Poppler release or a fix
in a linked library. That is a wish and no promise. A weekly check fails when something is
out of date. If you need a guaranteed time, build it yourself: the recipe and the source
are all here.

## Using it on files you do not trust

Poppler reads complex data and has had serious bugs. A static, small build has less in it,
but it does not make a parser safe. Run `pdftotext` as a separate process with a time
limit and a memory limit, as a user that can do nothing, with no network and a read-only
file system.
