# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0] - 2026-12-27

The first version. It has only been run on synthetic pages, not on the real Instagram page.

### Added
- `/archive-instagram` saves one Instagram conversation that is open in Safari as one Markdown file ([#129](https://github.com/PsychQuant/che-msg/issues/129)). Only the user can start it, and it has the user confirm the other person before it reads a message. It reads from the start of the conversation to its end in overlapping steps, with a random wait after each, and sends nothing. Every request names the confirmed person, and the page script answers nothing about the messages when the title bar shows another one.
- A result that is not shown to be complete says so: when the top did not settle, the profile card is not at the start or something is above it, the end was not reached, a part was on the screen in only one reading, two steps do not agree where they overlap, the first or last screen reads differently the second time, or the height of the conversation changed in any reply while it was read. It says so in the file's name (`-incomplete.md`), at the start of the file, in what is printed and with exit code 3.
- An output directory inside `.claude`, or inside a git work tree that does not ignore it, is refused before anything is read. Every work tree around it has to ignore it, and a directory git cannot answer for is refused. The same is checked before and after the file is written, for the place where the directory is then; when it fails afterwards, the file is removed. The file is written whole or not at all, with the mode 0600.
- Text is kept as the page shows it, with its line breaks, white space and emoji that have alternative text. Links and pictures that are not visible are left out.
- Messages and addresses are written as code blocks inside quotations, so a Markdown preview loads no picture and follows no link from them.
- `scripts/instagram-archive.sh` builds the command line tool `instagram-archive` from the source in the plugin. It needs Swift 6; no binary is downloaded.
