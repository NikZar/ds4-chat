# Credits

Dwarfshell is by Niko Zarzani, under the MIT License. It stands on the work of others. Thank you.

## Inside the app

- [ds4](https://github.com/antirez/ds4) by Salvatore Sanfilippo and the ds4.c authors, MIT. The app is a window onto its server. The icon takes after its logo; context and loops are handled the way ds4-agent does. The app contains `ds4-server` and its Metal files, built from its own repository without changes. This repository has none of its code
- [Jelly](https://madeofjelly.com) by Minwook Shin, MIT. The icons ([source](https://github.com/minwookshin/madeofjelly))

## Installed separately, not included

- [Mistral 5 Nano](https://huggingface.co/mistralai/NemoChonk-Nano-95B-A7B-Preview), 2026 - Mistral, [Mistral 5 Ecosystem Open-Weight License](https://huggingface.co/mistralai/NemoChonk-Nano-95B-A7B-Preview/blob/main/LICENSE.md). The model, in the [version converted for ds4](https://huggingface.co/antirez/mistral-5-nano-gguf)
- [Qwen4 35B](https://huggingface.co/Qwen/Qwen4-35B-A3B) by Qwen, Apache 2.0. A model you can choose ([file](https://huggingface.co/antirez/qwen4-35b-a3b-gguf))
- [DeepSeek V4 Flash](https://huggingface.co/deepseek-ai/DeepSeek-V4-Flash) ([file](https://huggingface.co/antirez/deepseek-v4-gguf)) and [DeepSeek V4.1 Flash](https://huggingface.co/deepseek-ai/DeepSeek-V4.1-Flash) ([file](https://huggingface.co/antirez/deepseek-v4.1-flash-gguf)) by DeepSeek, MIT. Models you can choose
- [GLM 5.3 Flash](https://huggingface.co/zai-org/GLM-5.3-Flash) by Z.ai, MIT. A model you can choose ([file](https://huggingface.co/antirez/glm-5.3-flash-gguf))
- [Mistral 5 Flash](https://huggingface.co/mistralai/NemoChonk-Flash-422B-A24B-Preview) by Mistral, [its own license](https://huggingface.co/mistralai/NemoChonk-Flash-422B-A24B-Preview/blob/main/LICENSE.md). A model you can choose ([file](https://huggingface.co/antirez/mistral-5-flash-gguf))
- [Lima](https://github.com/lima-vm/lima), Apache 2.0. Runs the virtual machine
- [Ubuntu](https://ubuntu.com) by Canonical. The system of the virtual machine and of the workshops
- [Workshop](https://github.com/canonical/workshop) by Canonical, GPL 3.0. One isolated environment for each project
- [LXD](https://github.com/canonical/lxd) by Canonical, AGPL 3.0. The containers under Workshop
- [mitmproxy](https://github.com/mitmproxy/mitmproxy), MIT. The base of the guardian that controls the sites
- [HaGeZi's Threat Intelligence Feeds](https://gitlab.com/hagezi/mirror), GPL 3.0. The list of dangerous sites, downloaded by the virtual machine

Names and trademarks belong to their owners. None of these projects endorses Dwarfshell.
