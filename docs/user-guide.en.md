# Meu Cloud user guide

Meu Cloud is your personal cloud. Your files and photos are kept on a server you own, at home,
not in another company's cloud. You use the same app on your phone (Android) and in your
computer's browser.

This guide is for everyday use. If you manage the server, see also
[For server administrators](#for-server-administrators) at the end.

> The first time you sign in, the app shows a short tutorial. You can see it again at any time in
> **More → How to use Meu Cloud**.

> **Português:** ver [guia-utilizador.md](guia-utilizador.md).

## Contents

1. [Signing in](#1-signing-in)
2. [Getting around](#2-getting-around)
3. [Uploading and organising files](#3-uploading-and-organising-files)
4. [Photos and phone backup](#4-photos-and-phone-backup)
5. [Sharing](#5-sharing)
6. [Recent and favourites](#6-recent-and-favourites)
7. [Trash and versions](#7-trash-and-versions)
8. [Vault: files only you can read](#8-vault)
9. [My account: theme, language, sessions and your data](#9-my-account)
10. [Common problems](#10-common-problems)
11. [For server administrators](#for-server-administrators)

---

## 1. Signing in

**You need:** the server address and an account. To create the account, the person who manages
the server sends you an **invite code**.

### First time: create your account with the invite

1. On the sign-in screen (with the server address filled in, on the phone), tap
   **I have an invite**.
2. Type the invite code (e.g. `K7RM-2XQP-9HTA`; capitals, spaces and dashes don't matter), then
   choose your username, your email (used to recover your password) and your password (twice).
3. Tick **I have read and accept the Terms and privacy**. You can tap the link to read them first.
4. Tap **Create account**: you are signed in straight away.

> Each invite works once and expires. If it says the invite is invalid or expired, ask for a new
> one.
>
> If the Terms change, the app shows them when you sign in and asks you to accept them again. If
> you don't accept, you are signed out.

### On the phone

1. Open the app.
2. Under **Server**, type the address you were given (for example `100.116.60.28:3000`).
3. Type your **Username** and **Password** and tap **Sign in**.

The address is remembered: next time you only need your password, and often not even that (the
session stays open).

### On the computer

1. Open the address you were given in your browser (for example `http://100.116.60.28:3000`).
2. Type your username and password and click **Sign in**.

### Forgot your password?

1. On the sign-in screen, tap **I forgot my password**.
2. Type your username or email and tap **Send code**.
3. Check your email, copy the 6-digit code and type it in the app with your new password (twice).
4. Tap **Save new password**.

> This only works if your account has an email address. If it doesn't, ask the server
> administrator.

---

## 2. Getting around

The app has four tabs. On the phone they are **at the bottom**; on the computer, in a **bar on the
left**.

| Tab        | What for                                                             |
| ---------- | -------------------------------------------------------------------- |
| **Files**  | Your folders and files. This is where you spend most of your time.   |
| **Photos** | All your photos and videos, by date and on a map.                    |
| **Recent** | What changed recently and your favourites.                           |
| **More**   | Everything else: links, requests, Vault, Trash, your account, sign out. |

Switching tabs loses nothing: if you were inside a folder, you are still there when you come back
to Files.

**Android "back" button:** inside a folder, it goes up one folder. In another tab, it goes back to
Files.

### The three spaces

At the top of Files you choose where you are:

- **Personal**: only you can see it.
- **Shared**: everyone with an account on this cloud can see and change it. Good for family
  things.
- **Shared with me**: folders other people shared with you (see [Sharing](#5-sharing)).

---

## 3. Uploading and organising files

### Upload

1. Go to **Files** and open the folder where you want to save.
2. Tap the **Upload** button (bottom right).
3. Choose the files.

You see the progress at the top of the screen. If the network drops halfway, the upload
**resumes on its own** when it comes back, without starting over.

- **A whole folder**: on the phone, **More options (⋮) → Upload folder**; on the computer, the
  folder-with-arrow icon in the top bar.
- **On the computer** you can simply **drag** files and folders into the window.

### Create folders

- Phone: **More options (⋮) → New folder**.
- Computer: the **New folder** icon in the top bar.

### What you can do with a file or folder

**Long-press** the file (or tap the **⋮** next to it) to open the menu:

- **Download** (a folder downloads as a **ZIP**)
- **Add to favourites**
- **Share link**, **Share with people**, **Request files** (see [Sharing](#5-sharing))
- **Versions** (see [Trash and versions](#7-trash-and-versions))
- **Rename**, **Copy**, **Cut (move)** (then go to the destination folder and tap **Paste** in the
  bar that appears at the bottom)
- **Select**, to choose several at once
- **Delete**, at the end of the menu, in red (it goes to the Trash)

### View files

Tap a photo, video or PDF to open it. For photos, swipe sideways to go to the next one and pinch
to zoom.

### Search

Tap the **magnifying glass**. Search looks for the **name** in every subfolder and also **inside**
documents (PDF, Word, Excel, PowerPoint, LibreOffice and text).

### Arrange the view

In the top bar: **Sort** (by name, date, size or type) and **View** (list, details, medium or large
icons).

---

## 4. Photos and phone backup

### See your photos

The **Photos** tab shows the photos and videos of the space you are in, by month. It also has a
**map** with the photos that have a location.

### Automatic backup (Android phone)

New photos and videos on your phone can go to the cloud **on their own**.

1. Go to **More → Photo backup**.
2. Turn backup on and choose the options (for example, **Wi-Fi only**, so it doesn't use mobile
   data).
3. Allow the app to see your photos when the phone asks.

While there are photos waiting to be sent, a **small indicator** appears in the top bar of Files
with how many are left. Tap it to see the status. A **crossed-out cloud** means the backup is
waiting for a network or Wi-Fi.

---

## 5. Sharing

There are three ways, all in the menu of a file or folder (long-press or ⋮):

### Share link (for people without an account)

1. **Share link**.
2. Optionally choose **until when** the link works and a **password**.
3. Create the link and send it (by message, email...).

Whoever opens the link can view or download the file (or folder) without an account. To see or
**revoke** your links: **More → My links**.

### Request files (someone sends files to you)

1. On a folder: **Request files**.
2. Send the link to whoever is going to send you files (they don't need an account).
3. What they send appears in that folder.

Your requests are in **More → My requests**.

### Share with people (with an account on this cloud)

1. On a folder in your **Personal** space: **Share with people**.
2. Type the person's username and choose whether they can **only view** or **edit**.

They will find the folder in **Files → Shared with me**.

---

## 6. Recent and favourites

- **Recent**: files that changed recently, in every folder.
- **Favourites**: what you marked with the **star** (file menu → **Add to favourites**).

Tap an item to go straight to the folder it is in.

---

## 7. Trash and versions

### Trash

What you delete goes to the **Trash** and is deleted for good automatically after a while (the app
tells you how long). Until then you can get it back:

1. **More → Trash**.
2. Tap the item → **Restore**. It goes back to where it was.

You can also **delete an item for good** or **Empty the Trash**.

### Versions

When you upload a file with the same name as one that already exists, the previous version is
**not lost**: it is kept (the last 10, for 30 days).

1. File menu → **Versions**.
2. Choose the version → **Restore**. The current version is kept too, so you can go back.

---

## 8. Vault

The **Vault** keeps files **encrypted** with a password of its own. Files are scrambled before they
leave your device: **not even the server administrator can read them**.

1. **More → Vault**, create the vault and choose a password.
2. **Keep the recovery key** the app shows you (on paper or in a password manager). It is the only
   way to recover the vault if you forget the password.
3. To use it: **open** it with the password, upload and view files, and close it when you are done.

> Without the password and without the recovery key, **nobody** can open the vault, not even the
> server administrator.

---

## 9. My account

In **More → My account**:

- **Theme**: light, dark or the device's.
- **Language**: Portuguese or English (by default, the device's).
- **Change password**: asks for your current password and the new one (twice). Sessions on other
  devices end; you stay signed in on this one.
- **Change email**: asks for your current password and the new email (used to recover your
  password).
- **Sign out of other devices**: if you lost your phone or signed in on a computer that isn't
  yours. Every other device is signed out; this one stays signed in.
- **Export my data**: downloads a ZIP with everything that is yours: your personal files, the Vault
  (still encrypted), your links, shares, favourites and requests, and your account details. On the
  phone, up to 300 MB; for more, use a computer's browser.
- **Terms and privacy**, **Licence** and **Open-source licences**: the legal texts.
- **Delete account**: permanently deletes your personal files. What is in the Shared space stays.
  If you want to keep a copy, export your data first.

To sign out: **More → Sign out**, at the end of the list.

**Accessibility.** The app works with your device's screen reader (TalkBack on Android, VoiceOver
on iPhone and Mac, NVDA or JAWS on Windows) and follows the system text size. If something is not
announced or can't be used, tell your server administrator. See the
[accessibility statement](legal/accessibility.md).

---

## 10. Common problems

| What happens | What to do |
| --- | --- |
| **The browser shows "This browser can't show Meu Cloud"** | The browser doesn't have WebGL enabled (or the computer is old, like some Macs running OpenCore). Try an up-to-date Chrome, Edge or Firefox; in Safari, turn on graphics acceleration. |
| **"Too many requests" when signing in** | After 10 wrong passwords the account is locked for 15 minutes. Wait, or use **I forgot my password**. |
| **"Out of space" when uploading** | You reached your quota or the server is full. Empty the Trash or delete what you don't need (**More → Space analysis** helps you find it). |
| **A public link no longer opens** | It expired or was revoked. Ask whoever shared it for a new one. |
| **Photo backup isn't sending** | By default it only sends over Wi-Fi. Check the status in **More → Photo backup**. |
| **The app can't reach the server** | Check the address and that you are on the same network (or connected to Tailscale when away from home). If nothing works, the server may be off or updating (1 to 2 minutes). |
| **I forgot my Vault password** | Use the **recovery key** you got when you created the Vault. Without it, nobody (not even the server administrator) can open the files. |

---

## For server administrators

If you are an administrator, on top of everything above you have **More → Server settings** (and
**More → Storage**). From there, in the app:

- **Storage**: how much space there is and how much each person uses; quotas.
- **Disk health**: warnings when a disk starts to fail (also by email).
- **Disks and redundancy**: combine disks so nothing is lost if one fails; replace a failed disk.
- **Off-site backup**: automatic, encrypted copy of everything to somewhere else (S3 cloud, another
  disk or an SFTP server). Download the **recovery kit** and keep it away from home.
- **Access from outside**: Tailscale or your own domain with HTTPS.
- **Disk folders**: add folders that already exist on the disks to the cloud, without copying them.
- **Network**: live traffic and speed tests.
- **Updates**: the installed version and whether there is a new one. Tap **Update now** (the server
  stops for 1 or 2 minutes; files are not touched) or turn on **Install automatically at night**.

### Inviting someone (More → Invites)

1. Tap **New invite**, choose how long it is valid (1, 7 or 30 days) and whether the account will
   be a **User** or an **Administrator**.
2. The code appears: **copy or share it now** (by message, for example). For security, it is not
   shown again.
3. The list shows each invite: unused (with its expiry), used or expired. An unused invite can be
   **revoked** (it stops working).

### From the command line (on the server, in `backend/`), to recover access

```sh
npm run cli -- list-users                 # list the accounts
npm run cli -- create-admin <name>        # create an administrator
npm run cli -- reset-password <name>      # set a new password
npm run cli -- set-email <name> <email>   # account email (to recover the password)
```

Technical details of each part: [docs/](.) (installation, disks, backup, access, storage).
