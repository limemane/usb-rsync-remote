# USB rsync remote

<p  align="center">
<img src="https://github.com/limemane/usb-rsync-remote/blob/main/usbRemote.png"/>
</p>

A USB remote with a display. Its role is to trigger a rsync backup after pressing a button, display live informations from rsync logs on the screen and finally show a message when the rsync task is done.

### Why

Personally I'm using this to trigger a backup from my home server to an external drive on the go, without needing to power on another computer. I know this could also be achieved by making a script to start a backup directly when plugging an external drive, but I wanted to get some data and also a clear confirmation that rsync was done and my drive unmounted before actually unplugging it, so I came to this solution ! 

### How

A light Python script has to run on the computer where the remote is plugged.
When the USB remote button is pressed, a serial command is sent to the computer.
As soon as the command is read by the Python script, it starts the bash script containing the rsync command of your choice, and rsync logs are then formatted and sent to the USB remote.

### Hardware involved

- ESP32
- OLED SSD1306 I2C display (SCL pin 22, SDA pin 21)
- one push button (pin 25)
- any computer able to run Python 3

# Manual installation

Clone this repo on your computer. The following instructions are intended for GNU/Linux but the Python script has also been tested on macOS. It should also work on Windows (I guess you could install rsync using pacman and you would have to run rsync with a batch script)

### Step 1: Get your ESP32 ready
- Using VSCode, install the Platform.io extension
- Connect your ESP32 to your computer
- Using VScode and Platform.io, open the ESP32 folder from the cloned rep then compile and upload the firmware to the ESP32.

### Step 2: Get your computer ready
- Install Python 3+
- Install the required Python librairies `pip3 install -r Host/requirements.txt`
- Open the config file `Host/config.yaml` and :
  - Set the path to the bash script containing your rsync command. The rsync parameter `--info=progress2` is mandartory in order to get the logs to show on the remote display. I'm using a script similar to this one for my own setup: https://github.com/limemane/usb-rsync-remote/blob/main/Host/example/rsync_start_script.sh
  - Set your ESP32 VID/PID. There are multiple ways to find these two values depending your OS: https://github.com/limemane/usb-rsync-remote/blob/main/Host/README.md
- Start the Python script as root `sudo python3 Host/usb_remote_listener.py`.

### Step 3: Profit!
- Now that your ESP32 contains the right firmware and you computer also runs the remote listener script, "Ready to start" should appear on the ESP32 OLED display as soon as you plug it in.
- Press the push button on the remote. The bash script you set in the config file should now start and rsync logs shloud be displayed on the ESP32 OLED display.

### Step 4: Start listener on computer startup (GNU/Linux)
- If you want usb_remote_listener.py to start automaticaly, copy the following service file (see https://github.com/limemane/usb-rsync-remote/blob/main/Host/example/usb-rsync-remote.service) into `/etc/systemd/system`. Don't forget to set your own WorkingDirectory path.
- Get systemd to read the newly created service file with `sudo systemctl daemon-reload`
- Enable the service `sudo systemctl enable usb-rsync-remote.service`
- Reboot your computer. The script should now run on startup.
- To check the service state and the logs you can use `sudo systemctl status usb-rsync-remote`

# Auto-installation script

You can also download and run the setup script `setup-host.sh` (no need to clone the repo).
This script is intended for Debian familly OS and has been succefully tested on :
- Debian 13
- Proxmox 9
Might also work (but has not been tested) on :
- Mint
- Ubuntu

The script will :
- guide the user along the installation
- ask to install needed dependencies (git, python3 and python-is-python3) using apt
- help to select the ESP32 to be used as the remote
- complete config.yaml with VID/PID of choosen ESP32
- create and enable the systemd service used to run the host script at boot

The script can also be used to uninstall what it created (remove systemd service and delete cloned repo).

This auto-install script has been implemented using AI. It as been lighly tested and should be used at your own risk.
If you don't want to run AI generated code on your server, please follow the manual installation instructions instead.

# AI disclosure

AI (Qwen running on local hardware) has only been used to implement the auto-installation script.
AI has NOT been used and will NOT be used in any other part of this project.