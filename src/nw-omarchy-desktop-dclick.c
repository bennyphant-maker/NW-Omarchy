/* nw-omarchy-desktop-dclick — run a command on a double left-click over
 * the desktop.
 *
 * bspwm offers no way to bind mouse clicks on the empty desktop, and
 * xbindkeys has no plain-text double-click syntax. Selecting ButtonPress
 * on the root window is rejected by this X server (BadAccess), and modern
 * bspwm (>= 0.9.10) puts per-output desktop windows
 * (_NET_WM_WINDOW_TYPE_DESKTOP, WM_CLASS "root"/"Bspwm") over the root
 * anyway, so empty-desktop clicks land on those windows. This listener
 * attaches to every desktop window it finds (falling back to its own
 * InputOnly window covering the screen, lowered to the bottom of the
 * stack, if no desktop window exists) and rescans periodically so monitor
 * hotplug / bspwm reloads are picked up. Clicks on real windows never
 * reach it. Two Button1 presses within 400 ms and 30 px apart count as a
 * double-click and run argv[1] via /bin/sh -c.
 *
 * Build: cc -O2 -o nw-omarchy-desktop-dclick nw-omarchy-desktop-dclick.c -lX11
 * Usage: nw-omarchy-desktop-dclick <command>
 */
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <errno.h>
#include <signal.h>
#include <sys/select.h>
#include <sys/wait.h>

#define MAX_WINS 32

static int got_error = 0;

static int xerr(Display *d, XErrorEvent *e)
{
    /* A desktop window may vanish between a rescan and XSelectInput; that's
     * expected and benign. Anything else is logged (and fails setup). */
    if (e->error_code == BadWindow || e->error_code == BadDrawable ||
        e->error_code == BadMatch)
        return 0;
    char buf[128];
    XGetErrorText(d, e->error_code, buf, sizeof buf);
    fprintf(stderr, "dclick: X error %s req=%d resid=0x%lx\n",
            buf, e->request_code, e->resourceid);
    got_error = 1;
    return 0;
}

static long now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long)ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

/* Collect every child of root carrying _NET_WM_WINDOW_TYPE_DESKTOP. */
static int collect_desktop_windows(Display *dpy, Window root,
                                   Window *out, int max)
{
    static const char name_type[] = "_NET_WM_WINDOW_TYPE";
    static const char name_desk[] = "_NET_WM_WINDOW_TYPE_DESKTOP";
    Atom type;
    int fmt;
    unsigned long n, extra;
    unsigned char *data = NULL;
    Window r, parent, *children = NULL;
    unsigned int nchildren, i;
    int count = 0;
    Atom at_type = XInternAtom(dpy, name_type, False);
    Atom at_desk = XInternAtom(dpy, name_desk, False);

    if (!XQueryTree(dpy, root, &r, &parent, &children, &nchildren))
        return 0;
    for (i = 0; i < nchildren && count < max; i++) {
        data = NULL;
        type = None;
        n = 0;
        extra = 0;
        if (XGetWindowProperty(dpy, children[i], at_type, 0, 1, False,
                               XA_ATOM, &type, &fmt, &n, &extra,
                               &data) == Success && data && n > 0) {
            if (((Atom *)data)[0] == at_desk)
                out[count++] = children[i];
        }
        if (data)
            XFree(data);
    }
    if (children)
        XFree(children);
    return count;
}

static Window wins[MAX_WINS];
static int nwins = 0;
static Window fallback_win = 0;

static int window_in(Window w, Window *list, int n)
{
    for (int i = 0; i < n; i++)
        if (list[i] == w)
            return 1;
    return 0;
}

static void refresh_windows(Display *dpy, Window root, int W, int H)
{
    Window fresh[MAX_WINS];
    int n = collect_desktop_windows(dpy, root, fresh, MAX_WINS);

    if (n == 0) {
        /* No desktop window: cover the screen with our own InputOnly
         * window, parked at the bottom of the stack. */
        if (fallback_win == 0) {
            XSetWindowAttributes wa;
            memset(&wa, 0, sizeof wa);
            wa.override_redirect = True;
            fallback_win = XCreateWindow(dpy, root, 0, 0, W, H, 0, 0,
                                         InputOnly, CopyFromParent,
                                         CWOverrideRedirect, &wa);
        }
        XSelectInput(dpy, fallback_win, ButtonPressMask);
        XMapWindow(dpy, fallback_win);
        XLowerWindow(dpy, fallback_win);
        fresh[n++] = fallback_win;
    } else if (fallback_win != 0) {
        XUnmapWindow(dpy, fallback_win);
    }

    for (int i = 0; i < n; i++)
        XSelectInput(dpy, fresh[i], ButtonPressMask);

    /* Stop listening on windows that disappeared or are no longer desktop. */
    for (int i = 0; i < nwins; i++) {
        if (!window_in(wins[i], fresh, n))
            XSelectInput(dpy, wins[i], NoEventMask);
    }

    XSync(dpy, False);
    got_error = 0; /* errors from stale windows above are expected */
    memcpy(wins, fresh, sizeof(Window) * (size_t)n);
    nwins = n;
}

static void spawn_command(const char *cmd)
{
    pid_t pid = fork();
    if (pid == 0) {
        setsid();
        execl("/bin/sh", "sh", "-c", cmd, (char *)NULL);
        _exit(127);
    }
    /* SIGCHLD is ignored (SIG_IGN) in main, so the child is auto-reaped. */
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: %s <command>\n", argv[0]);
        return 2;
    }

    /* Auto-reap command children so repeated double-clicks never leave
     * zombies behind. */
    signal(SIGCHLD, SIG_IGN);

    Display *dpy = XOpenDisplay(NULL);
    if (!dpy)
        return 1;
    XSetErrorHandler(xerr);

    int scn = DefaultScreen(dpy);
    Window root = RootWindow(dpy, scn);
    int W = DisplayWidth(dpy, scn), H = DisplayHeight(dpy, scn);

    refresh_windows(dpy, root, W, H);
    if (got_error) {
        fprintf(stderr, "dclick: window setup failed\n");
        return 3;
    }
    if (nwins > 0) {
        fprintf(stderr, "dclick: watching %d desktop window(s), first 0x%lx\n",
                nwins, wins[0]);
    }

    int xfd = ConnectionNumber(dpy);
    long last_time = 0;
    int last_x = -1000, last_y = -1000;

    for (;;) {
        while (XPending(dpy)) {
            XEvent ev;
            XNextEvent(dpy, &ev);
            if (ev.type != ButtonPress || ev.xbutton.button != Button1)
                continue;

            long now = now_ms();
            int dx = ev.xbutton.x_root - last_x;
            int dy = ev.xbutton.y_root - last_y;
            if (last_time && now - last_time < 400 &&
                dx * dx + dy * dy < 900) {
                spawn_command(argv[1]);
                last_time = 0; /* consume: a triple click does not refire */
            } else {
                last_time = now;
                last_x = ev.xbutton.x_root;
                last_y = ev.xbutton.y_root;
            }
        }

        fd_set fds;
        FD_ZERO(&fds);
        FD_SET(xfd, &fds);
        struct timeval tv;
        tv.tv_sec = 0;
        tv.tv_usec = 500000; /* rescan desktop windows twice a second */
        int r = select(xfd + 1, &fds, NULL, NULL, &tv);
        if (r < 0) {
            if (errno == EINTR)
                continue;
            break;
        }
        if (r == 0) {
            refresh_windows(dpy, root, W, H);
            XFlush(dpy);
        }
    }
    return 0;
}
