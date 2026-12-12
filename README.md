# <img alt="croaqd logo white" src="https://github.com/user-attachments/assets/5d0e2898-49e7-4bb8-a1b7-9504a18da0a9" />
### *"At least it's not a smartphone app"*
**croaqd** is a free and open source (AGPL 3.0) multi-platform application written in [C3](https://c3-lang.org/) for configuring the [CRKD Guitar Controller (Multi-Platform)](https://crkd.gg/products/lp-bluebuerry-burst-multi-platform) based on reverse-engineering of the CRKD CTRL mobile app and CRKD Guitar Controller firmware.<br>
I created this application because I vehemently disagree with the idea that a piece of hardware like this--especially for the price--should have configuration only be possible from a smartphone app with silly "Collect-em-all!" dark patterns and a questionable level of data privacy.

**NOTE: VERY UNDER CONSTRUCTION. Windows and MacOS WILL be supported alongside Linux very soon, but right now this app is Linux-only and AppImage-only. This should only be temporary.**<br>

This README is **NOT** AI-Generated, but the code here currently is. The 'croaqd' logo is made by me, and I am committed to barring AI use for any non-code/non-structural aspects of the application. See the [AI Disclosure/Statement](https://github.com/croaqd-dev/croaqd-app/blob/main/README.md#ai-disclosurestatement) section for more information.

<img alt="Guitar menu screenshot" src="https://github.com/user-attachments/assets/048b861e-0b15-46f4-9450-02ae8c1e910b" />
<img width="1172" height="872" alt="image" src="https://github.com/user-attachments/assets/1f7390f7-2523-4a95-97e8-dc3662436608" />


# Features
- **Controller Configuration can be saved to and loaded from a local file**
- **Default controller mappings are fully implemented and detailed in the UI**
- **Designed to be as portable and self-contained as possible**
- **Nearly all options from the CRKD CTRL app are able to be modified, including:**
  - Button Mapping (Mode 1, Modes 5–8)
  - Strum Bar Sensitivity
  - Haptic Feedback
  - Fret Neck RGB Preset (Off, White, Purple, Slow Wave, Fast Wave)
  - Fret Neck RGB Brightness
  - Fret Neck RGB Reactive Lighting (toggle)
  - Calibrate and Reset Tilt Sensor Angles, with live view of accelerometer input
  - USB Polling Rate
  - Input Sync Level
  - Pro Tune Presets (Tune 1–5)
- **UI and mapping modes for all major games the controller supports or can support, including:***
  - Clone Hero
  - YARG
  - Guitar Hero
  - Rock Band
  - Fortnite Festival
  - Stage Tour
  - GITADORA / GuitarFreaks
<img alt="image" src="https://github.com/user-attachments/assets/99990a0f-6ef2-4a0a-a731-9deae9bd8bbf" />
<img alt="image" src="https://github.com/user-attachments/assets/fcb217d3-4246-4221-8452-b366a6c30b25" />
<img alt="image" src="https://github.com/user-attachments/assets/3f883b69-b4c7-48c3-be9f-eb9979dbfdeb" />
<img alt="image" src="https://github.com/user-attachments/assets/2d76439d-d8de-4997-9f93-defa05f9bd52" />

# Installation
## Windows (COMING SOON): 
- TODO
## MacOS (COMING SOON): 
- Download the .dmg file from the Releases tab, and move the application file contained therein to your Applications folder.
## Linux: 
### AppImage
- Download the .AppImage file from the Releases tab and place it wherever you like. 
### Building from Source
- TODO

# FAQ
Q: Does this application support \*configuration feature present in CRKD CTRL\*<br>
A: Yes, barring one very specific function, which is...[keep reading]

Q: Can this application update the firmware of my CRKD Guitar Controller?<br>
A: **No, it cannot. That said, CRKD offers a Windows .exe utility on their [Firmware](https://crkd.gg/pages/firmware) page, so updating the guitar controller can be done outside of the mobile app already.

Q: Will firmware updating ever be added to croaqd?<br>
A: **I'm looking into whether this can safely (and not illegally) be implemented, but there's a real chance that this WILL NOT EVER BE ADDED TO THE APPLICATION. Do not spam me with issues or pull requests about this.**

# AI Disclosure/Statement
This program was made as a spare-time project with the help of Claude on the part of the code and much of the reverse-engineering. This program was also made with the intent of seeing how well the C3 Programming Language could be used to make a multi-platform desktop application, given my professional experience lies mostly with other languages and other variants of C/C++/C#. I have tried to ensure the code is as sensible, human-maintainable, and optimized as possible despite my initial inexperience with C3, and plan to continue full manual review and interrogation of the code as I work on it.<br>
The 'croaqd' logo is made by me by hand in PhotoPea, and I am committed to barring AI use for any non-code/non-structural aspects of the application. I will never AI-generate logos, vector icons, sounds, graphic design elements, etc. Anything here now is a placeholder built out of code, intentionally leaving space for human art and creativity to shape the look and feel of the app, just as I designed the technical design documents, features, scope, etc without AI and continue to direct and shape it at every turn in lieu of being able to fully contribute code on the same level. These tools are good autocomplete++ and wide-breadth-searching utilities, but they're not anything more than tools, nor should they be. AI will never replace human ingenuity, even if it can regurgitate proper code, identify patterns, and fit lots of pieces together. We must not forsake our responsibility to design and direct with intention what we do and make.

# License, Copyright, Warranty, Et Cetera
### **Trademarks and affiliation**
croaqd is an independent and unofficial project. It is not made, endorsed, sponsored or supported by CRKD or any of its affiliates. CRKD, CRKD CTRL, the CRKD logo and the names of CRKD products are trademarks or registered trademarks of their respective owner. Other names used here, such as GITADORA, GuitarFreaks, Clone Hero, YARG, Guitar Hero, Rock Band, Stage Tour, Fortnite, and JieLi, belong to their respective owners. All of these names are used only to describe what croaqd works with. croaqd contains no code, firmware or artwork from CRKD or JieLi. It talks to the guitar using information found through independent reverse engineering for interoperability.<br>

### **No warranty, use at your own risk**
croaqd is provided "as is", without warranty of any kind, express or implied, and without support. It ideally won't, but changing your controller's settings may stop it from working properly, damage it permanently, or void its manufacturer warranty. You use croaqd entirely at your own risk. The authors and contributors are not liable for any damage, data loss or other harm resulting from its use. See the LICENSE file (GNU AGPL-3.0, sections 15 and 16) for the full terms.
