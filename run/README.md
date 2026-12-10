This folder is meant to contain your simulation folders for running the model.

The subfolder `template/` contains files to run the model that the user is most likely to edit in the course of setting up their simulations, e.g. namelists, simulation.conf. 
The subfolder `commons/` contains other scripts that are needed to run but don't require edits for specific simulations. The scripts are separated in this way to make the process of syncing changes easier for the user.

*For a new simulation set-up*, make a copy of `template/` named for example `run_<region>_<chemistry -module>_<resolution>_<period>/`. Note that the prefix `run_` is required for your new folders to be git-ignored.
