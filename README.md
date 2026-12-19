# Factory
## A more flexible replacement for Create's Factory Gauges.

The Create Factory Gauge has a major limitation, that being that it can't send more than 9 different items at the same time. <br>
It is possible to get around this, but for complex multi-step recipes, it gets very complex, very fast.

This CC:Tweaked Basalt 2.5 application is designed to fit in a single Floppy Disk, and can have an unlimited number of unique items per recipe, with NBT filtering. 

This project is mostly human-written with a small amount of heavily modified AI generated code for the tedious stuff.

## How do I install this?

Run the install script:
```sh
wget run https://github.com/NikkiOfTheValley/factory/releases/download/latest/install.lua
```
Then, select the version you want in the install script.

"Minified latest release" is recommended if you're installing to 
a floppy disk, as it's the smallest. 

"Latest release" is recommended if you're installing to a computer, 
but want it to take up a bit less space than the development
version, as `factory.lua` and `logistics.lua` are compressed. 

"Development version" is recommended if you either want the most 
up-to-date version, or if you want to read and edit the scripts.

Finally, run `run.lua` (Or `factory.lua`, if you installed the development version) from the new `factory` directory.
Do not try to run it from anywhere else, as the script is very likely to break.

## How do I use this?

### Create a Recipe
You can assign its `Input`s and `Result` from all the items   Factory has ever seen in the stock, even if that item isn't currently in the stock. <br>
That information is stored in the `valid_items` file, so it is recommended to keep the `valid_items` file when resetting the configuration.
The `Address` list is a list of all the addresses Factory can send the request to. <br>
If one `Address` already has an outstanding request, Factory will use the other ones. <br>
This allows multiple requests to be processed in parallel.
### Create a Gauge
You can assign its `Item` to an item produced by a Recipe. <br> 
The Gauge's `Cnt` (Count) is the number of items in the stock. <br>
The Gauge's `Lvl` (Level) controls at what point the Gauge will request more.

For example, if a Gauge is at 10 `Cnt` and its `Lvl` is `>= 9`, then the Gauge will request some number of `Item`. <br>
If that Gauge's `Lvl` was `<= 10`, then if the number of items resulting from all of the matching Recipes was greater than 10, it wouldn't request any items. <br>
You can also filter Gauges by NBT, any NBT, and no NBT. 
This changes what items are counted by the Gauge.
### Watch your factory come to life!
That's all you have to do! <br>
Well, unless you misconfigure something or find a bug. <br>
Speaking of which:

## Bugs

This is a very much cobbled together piece of software I made 
in about a week. It will have bugs. 
I try to keep the bugs out of the releases, but I'm only one 
person, and this is a fairly complicated bit of software. 

Feel free to open an issue if you find a bug, though I'd 
recommend running the development version before submitting 
an issue, as the bug may be fixed already, just not released yet. 

However, it isn't a good idea to always run the development 
version, as the most up-to-date version may not even run, 
or changes may have introduced more bugs that haven't been 
fixed yet.

## Current planned features

* Create: Power Grid integration, monitoring power consumption and 
  shutting off sections of a factory that are not in use.
* Priority for different Recipes, allowing the user to select a 
  specific Recipe to use unless the ingredients are not available or there is an outstanding request.
* Multi-Address Recipes, allowing the user to select multiple 
  addresses per Recipe that will be used in parallel to process multiple requests at once. <br>
  For example, in the current version, assigning 2 Recipes to a single "Mixer" address will cause the Gauges assigned to the Recipes to wait for each other to complete. <br>
  With a Multi-Address Recipe, the user could simply add "Mixer 1" and "Mixer 2" to the list of addresses, and both Gauges could send their requests in parallel.