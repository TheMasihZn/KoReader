import java.awt.*;
import java.awt.datatransfer.*;
import java.awt.event.*;
import java.awt.image.BufferedImage;
import java.awt.image.DataBufferInt;
import java.io.ByteArrayOutputStream;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.*;
import java.util.List;
import java.util.concurrent.*;
import java.util.function.Consumer;
import java.util.zip.Inflater;
import javax.imageio.ImageIO;
import javax.swing.*;

/**
 * UniOS's windows as windows of this system (functions/hostWindows.function). One file, nothing but Java 11 or newer:
 *   java -jar uniosWindows.jar [http://127.0.0.1:7304/#key=…] [--app <id>]… [--monitor] [--zoom 1.2]
 * The other side is frontend/apps/kos/hostserver.lua; its head describes what goes over the line.
 */
public final class UniosWindows {
    private static final Map<Integer, String> KEYS = Map.ofEntries(
        Map.entry(KeyEvent.VK_ENTER, "Press"), Map.entry(KeyEvent.VK_ESCAPE, "Back"), Map.entry(KeyEvent.VK_BACK_SPACE, "Backspace"),
        Map.entry(KeyEvent.VK_DELETE, "Del"), Map.entry(KeyEvent.VK_LEFT, "Left"), Map.entry(KeyEvent.VK_RIGHT, "Right"),
        Map.entry(KeyEvent.VK_UP, "Up"), Map.entry(KeyEvent.VK_DOWN, "Down"), Map.entry(KeyEvent.VK_HOME, "KeyHome"),
        Map.entry(KeyEvent.VK_END, "End"), Map.entry(KeyEvent.VK_PAGE_UP, "RPgBack"), Map.entry(KeyEvent.VK_PAGE_DOWN, "RPgFwd"),
        Map.entry(KeyEvent.VK_TAB, "Tab"));
    private static final Color PAGE = new Color(0x0b1026), INK = new Color(0xcfd8f5), LINE = new Color(0x2a3566);

    private final Map<Integer, Window> windows = new HashMap<>(); // only the drawing thread touches it
    private final List<String> first = new ArrayList<>();
    private final ExecutorService out = Executors.newSingleThreadExecutor(r -> { Thread t = new Thread(r, "send"); t.setDaemon(true); return t; });
    private String host = "127.0.0.1:7304", key = "";
    private boolean monitor;
    private double zoom = 1, density = 2;
    private WebSocket line;
    private JFrame home;
    private JPanel grid;
    private JLabel say;
    private boolean direct; // programs were named: no list of them, and the end with the last window

    public static void main(String[] args) {
        UniosWindows u = new UniosWindows();
        for (int i = 0; i < args.length; i++) {
            if (args[i].equals("--monitor")) u.monitor = true;
            else if (args[i].equals("--app") && i + 1 < args.length) { u.first.add(args[++i]); u.direct = true; }
            else if (args[i].equals("--zoom") && i + 1 < args.length) u.zoom = Double.parseDouble(args[++i]);
            else u.address(args[i]);
        }
        SwingUtilities.invokeLater(u::start);
    }

    private boolean address(String text) {
        text = text.trim();
        if (text.contains("://")) {
            URI uri = URI.create(text);
            host = uri.getHost() + ":" + (uri.getPort() > 0 ? uri.getPort() : 7304);
            for (String part : Objects.toString(uri.getFragment(), "").split("&")) if (part.startsWith("key=")) key = part.substring(4);
        } else key = text;
        return !key.isEmpty();
    }

    private void start() {
        while (key.isEmpty()) {
            String s = JOptionPane.showInputDialog(null, "The key that UniOS shows in \"Windows elsewhere\":", "UniOS", JOptionPane.PLAIN_MESSAGE);
            if (s == null) System.exit(0);
            address(s);
        }
        if (!direct && !monitor) {
            home = new JFrame("UniOS");
            grid = new JPanel(new GridLayout(0, 3, 8, 8));
            grid.setBackground(PAGE);
            grid.setBorder(BorderFactory.createEmptyBorder(8, 8, 8, 8));
            say = new JLabel("Connecting…");
            say.setForeground(INK);
            say.setBorder(BorderFactory.createEmptyBorder(8, 8, 0, 8));
            JScrollPane scroll = new JScrollPane(grid);
            scroll.setBorder(null);
            scroll.getVerticalScrollBar().setUnitIncrement(24);
            home.getContentPane().setBackground(PAGE);
            home.add(say, BorderLayout.NORTH);
            home.add(scroll);
            home.setSize(640, 560);
            home.setLocationByPlatform(true);
            home.setDefaultCloseOperation(JFrame.EXIT_ON_CLOSE);
            home.setVisible(true);
        }
        String at = "ws://" + host + "/windows?mode=" + (monitor ? "monitor" : "windows") + "&key=" + key.replaceAll("[^A-Za-z0-9-]", "");
        HttpClient.newBuilder().proxy(HttpClient.Builder.NO_PROXY).build().newWebSocketBuilder().connectTimeout(java.time.Duration.ofSeconds(10))
            .buildAsync(URI.create(at), new Line()).whenComplete((ws, err) -> {
                if (err != null) end("No connection to " + host + ". Is the key right, and is \"Windows elsewhere\" on?");
            });
    }

    private void end(String why) {
        SwingUtilities.invokeLater(() -> {
            for (Window w : windows.values()) w.frame.dispose();
            windows.clear();
            JOptionPane.showMessageDialog(home, why, "UniOS", JOptionPane.INFORMATION_MESSAGE);
            System.exit(1);
        });
    }

    /** What comes over the line. */
    private final class Line implements WebSocket.Listener {
        private final StringBuilder text = new StringBuilder();
        private final ByteArrayOutputStream bytes = new ByteArrayOutputStream();

        @Override public void onOpen(WebSocket ws) { line = ws; ws.request(1); }

        @Override public CompletionStage<?> onText(WebSocket ws, CharSequence data, boolean last) {
            text.append(data);
            if (last) {
                Object m = new Json(text.toString()).value();
                text.setLength(0);
                SwingUtilities.invokeLater(() -> message((Map<?, ?>) m));
            }
            ws.request(1);
            return null;
        }

        @Override public CompletionStage<?> onBinary(WebSocket ws, ByteBuffer data, boolean last) {
            byte[] part = new byte[data.remaining()];
            data.get(part);
            bytes.writeBytes(part);
            if (last) {
                byte[] all = bytes.toByteArray();
                bytes.reset();
                picture(all);
            }
            ws.request(1);
            return null;
        }

        @Override public CompletionStage<?> onClose(WebSocket ws, int status, String why) { end("The connection ended. The programs are still running on the device."); return null; }
        @Override public void onError(WebSocket ws, Throwable e) { end("The connection ended. The programs are still running on the device."); }
    }

    private void send(String json) {
        out.execute(() -> { try { line.sendText(json, true).get(10, TimeUnit.SECONDS); } catch (Exception e) { /* onError or onClose says it */ } });
    }

    private static int num(Object o) { return ((Number) o).intValue(); }

    private void message(Map<?, ?> m) {
        switch ((String) m.get("t")) {
            case "apps":
                if (m.get("density") != null) density = ((Number) m.get("density")).doubleValue();
                if (home != null) {
                    say.setText("Programs of " + m.get("name") + ". Each one opens as a window of this system.");
                    grid.removeAll();
                    for (Object o : (List<?>) m.get("apps")) grid.add(button((Map<?, ?>) o));
                    home.setSize(Math.max(home.getWidth(), grid.getPreferredSize().width + 40), home.getHeight());
                    home.validate();
                }
                for (String app : first) launch(app);
                first.clear();
                break;
            case "window": {
                int id = num(m.get("id"));
                Window w = windows.get(id);
                if (w == null) windows.put(id, w = new Window(id, Boolean.TRUE.equals(m.get("main")), (String) m.get("app"), num(m.get("w")), num(m.get("h"))));
                w.frame.setTitle((String) m.get("title"));
                w.sized(num(m.get("w")), num(m.get("h")));
                break;
            }
            case "gone": {
                Window w = windows.remove(num(m.get("id")));
                if (w != null) w.frame.dispose();
                if (windows.isEmpty() && home == null) System.exit(0);
                break;
            }
            case "copied":
                Toolkit.getDefaultToolkit().getSystemClipboard().setContents(new StringSelection((String) m.get("text")), null);
                break;
            case "refused":
                JOptionPane.showMessageDialog(home, m.get("app") + " could not open: " + m.get("why"), "UniOS", JOptionPane.INFORMATION_MESSAGE);
                if (windows.isEmpty() && home == null) System.exit(1);
                break;
            default:
        }
    }

    private void launch(String app) {
        send("{\"t\":\"launch\",\"app\":" + Json.quote(app) + ",\"w\":" + Math.round(560 * density / zoom) + ",\"h\":" + Math.round(680 * density / zoom) + "}");
    }

    private JButton button(Map<?, ?> app) {
        String id = (String) app.get("id");
        JButton b = new JButton((String) app.get("title"));
        b.setHorizontalAlignment(SwingConstants.LEFT);
        b.setBackground(PAGE);
        b.setForeground(INK);
        b.setContentAreaFilled(false);
        b.setBorder(BorderFactory.createCompoundBorder(BorderFactory.createLineBorder(LINE), BorderFactory.createEmptyBorder(12, 8, 12, 8)));
        b.addActionListener(e -> launch(id));
        icon(id, i -> b.setIcon(new ImageIcon(light(i).getScaledInstance(24, 24, Image.SCALE_SMOOTH))));
        return b;
    }

    /** The picture is black on white; here it lies on a dark page. */
    private static Image light(BufferedImage i) {
        BufferedImage o = new BufferedImage(i.getWidth(), i.getHeight(), BufferedImage.TYPE_INT_ARGB);
        for (int y = 0; y < i.getHeight(); y++) for (int x = 0; x < i.getWidth(); x++) o.setRGB(x, y, (255 - (i.getRGB(x, y) >> 8 & 255)) << 24 | 0xcfd8f5);
        return o;
    }

    private void icon(String app, Consumer<BufferedImage> use) {
        out.execute(() -> {
            try {
                java.net.URLConnection c = new java.net.URL("http://" + host + "/icon/" + app + ".png?key=" + key.replaceAll("[^A-Za-z0-9-]", "")).openConnection(Proxy.NONE);
                c.setConnectTimeout(5000);
                c.setReadTimeout(5000);
                BufferedImage i = ImageIO.read(c.getInputStream());
                if (i != null) SwingUtilities.invokeLater(() -> use.accept(i));
            } catch (Exception e) { /* the name is enough */ }
        });
    }

    private static final class Proxy { static final java.net.Proxy NONE = java.net.Proxy.NO_PROXY; }

    private void picture(byte[] all) {
        ByteBuffer b = ByteBuffer.wrap(all).order(ByteOrder.LITTLE_ENDIAN);
        if (b.get() != 1) return;
        int id = b.getInt(), x = b.getShort() & 65535, y = b.getShort() & 65535, w = b.getShort() & 65535, h = b.getShort() & 65535;
        byte[] raw = new byte[w * h * 4];
        Inflater z = new Inflater();
        try {
            z.setInput(all, 13, all.length - 13);
            for (int n = 0, got; n < raw.length && (got = z.inflate(raw, n, raw.length - n)) > 0; ) n += got;
        } catch (java.util.zip.DataFormatException e) { return; } finally { z.end(); }
        SwingUtilities.invokeLater(() -> {
            Window win = windows.get(id);
            if (win != null) win.draw(raw, x, y, w, h);
            send("{\"t\":\"ack\",\"id\":" + id + "}");
        });
    }

    /** One window of UniOS. */
    private final class Window extends JPanel {
        final int id;
        final boolean main;
        final JFrame frame = new JFrame();
        private BufferedImage image;
        private final javax.swing.Timer rest = new javax.swing.Timer(120, e -> tellSize());
        private Point moved;
        private final javax.swing.Timer soon = new javax.swing.Timer(12, e -> { if (moved != null) at("move", moved, ""); moved = null; });
        private boolean held;

        Window(int id, boolean main, String app, int w, int h) {
            this.id = id;
            this.main = main;
            rest.setRepeats(false);
            soon.setRepeats(false);
            Rectangle room = GraphicsEnvironment.getLocalGraphicsEnvironment().getMaximumWindowBounds();
            double s = main ? Math.min(1, Math.min(room.width * 0.95 / w, room.height * 0.9 / h)) : zoom / density;
            setPreferredSize(new Dimension((int) Math.round(w * s), (int) Math.round(h * s)));
            setBackground(PAGE);
            setFocusable(true);
            setFocusTraversalKeysEnabled(false);
            frame.setContentPane(this);
            frame.pack();
            frame.setLocationByPlatform(true);
            frame.setDefaultCloseOperation(WindowConstants.DO_NOTHING_ON_CLOSE); // the program may ask about unsaved work first
            frame.addWindowListener(new WindowAdapter() {
                @Override public void windowClosing(WindowEvent e) { if (main) System.exit(0); send("{\"t\":\"close\",\"id\":" + id + "}"); }
            });
            if (app != null) icon(app, frame::setIconImage);
            addComponentListener(new ComponentAdapter() { @Override public void componentResized(ComponentEvent e) { if (!main) rest.restart(); repaint(); } });
            MouseAdapter mouse = new MouseAdapter() {
                @Override public void mousePressed(MouseEvent e) { requestFocusInWindow(); if (e.getButton() == 1) { held = true; at("down", e.getPoint(), ""); } }
                @Override public void mouseDragged(MouseEvent e) { if (held) { moved = e.getPoint(); if (!soon.isRunning()) soon.start(); } }
                @Override public void mouseReleased(MouseEvent e) {
                    if (e.getButton() != 1 || !held) return;
                    held = false;
                    moved = null;
                    at("move", e.getPoint(), "");
                    at("up", e.getPoint(), "");
                }
                @Override public void mouseWheelMoved(MouseWheelEvent e) { if (e.getWheelRotation() != 0) at("wheel", e.getPoint(), ",\"steps\":" + (e.getWheelRotation() > 0 ? -1 : 1)); }
            };
            addMouseListener(mouse);
            addMouseMotionListener(mouse);
            addMouseWheelListener(mouse);
            addKeyListener(new KeyAdapter() {
                @Override public void keyPressed(KeyEvent e) {
                    boolean command = (e.isControlDown() || e.isAltDown()) && !e.isAltGraphDown();
                    if (e.isControlDown() && e.getKeyCode() == KeyEvent.VK_V) { paste(); return; }
                    String name = KEYS.get(e.getKeyCode());
                    if (name == null && command && e.getKeyCode() >= KeyEvent.VK_A && e.getKeyCode() <= KeyEvent.VK_Z) name = String.valueOf((char) e.getKeyCode());
                    if (name != null) send("{\"t\":\"key\",\"id\":" + id + ",\"key\":\"" + name + "\",\"held\":{\"Ctrl\":" + e.isControlDown() + ",\"Alt\":" + e.isAltDown() + ",\"Shift\":" + e.isShiftDown() + "}}");
                }
                @Override public void keyTyped(KeyEvent e) {
                    char c = e.getKeyChar();
                    if (c >= 32 && c != 127 && c != KeyEvent.CHAR_UNDEFINED && (!e.isControlDown() && !e.isAltDown() || e.isAltGraphDown())) type(String.valueOf(c));
                }
            });
            frame.setVisible(true);
            requestFocusInWindow();
        }

        private void type(String s) { send("{\"t\":\"text\",\"id\":" + id + ",\"text\":" + Json.quote(s) + "}"); }

        private void paste() {
            try { type((String) Toolkit.getDefaultToolkit().getSystemClipboard().getData(DataFlavor.stringFlavor)); } catch (Exception e) { /* no text there */ }
        }

        private void at(String t, Point p, String more) {
            if (image == null) return;
            send("{\"t\":\"" + t + "\",\"id\":" + id + ",\"x\":" + (long) (p.x * (double) image.getWidth() / getWidth()) + ",\"y\":" + (long) (p.y * (double) image.getHeight() / getHeight()) + more + "}");
        }

        private void tellSize() { send("{\"t\":\"size\",\"id\":" + id + ",\"w\":" + Math.round(getWidth() * density / zoom) + ",\"h\":" + Math.round(getHeight() * density / zoom) + "}"); }

        void sized(int w, int h) { if (image == null || image.getWidth() != w || image.getHeight() != h) image = new BufferedImage(w, h, BufferedImage.TYPE_INT_RGB); }

        void draw(byte[] raw, int x, int y, int w, int h) {
            if (image == null || x + w > image.getWidth() || y + h > image.getHeight()) return;
            int[] px = ((DataBufferInt) image.getRaster().getDataBuffer()).getData();
            for (int line = 0, i = 0; line < h; line++) {
                int o = (y + line) * image.getWidth() + x;
                for (int c = 0; c < w; c++, i += 4) px[o++] = (raw[i] & 255) << 16 | (raw[i + 1] & 255) << 8 | raw[i + 2] & 255;
            }
            repaint();
        }

        @Override protected void paintComponent(Graphics g) {
            super.paintComponent(g);
            if (image == null) return;
            Graphics2D d = (Graphics2D) g;
            d.setRenderingHint(RenderingHints.KEY_INTERPOLATION, RenderingHints.VALUE_INTERPOLATION_BILINEAR);
            d.drawImage(image, 0, 0, getWidth(), getHeight(), null);
        }
    }

    /** As much JSON as the other side writes. */
    private static final class Json {
        private final String s;
        private int i;
        Json(String s) { this.s = s; }

        static String quote(String t) {
            StringBuilder b = new StringBuilder("\"");
            for (char c : t.toCharArray()) {
                if (c == '"' || c == '\\') b.append('\\').append(c);
                else if (c < 32) b.append(String.format("\\u%04x", (int) c));
                else b.append(c);
            }
            return b.append('"').toString();
        }

        private char skip() { while (i < s.length() && Character.isWhitespace(s.charAt(i))) i++; return s.charAt(i); }

        Object value() {
            char c = skip();
            if (c == '{') {
                Map<String, Object> m = new LinkedHashMap<>();
                i++;
                while (skip() != '}') {
                    if (s.charAt(i) == ',') { i++; skip(); }
                    String k = string();
                    skip();
                    i++;
                    m.put(k, value());
                }
                i++;
                return m;
            }
            if (c == '[') {
                List<Object> l = new ArrayList<>();
                i++;
                while (skip() != ']') { if (s.charAt(i) == ',') i++; l.add(value()); }
                i++;
                return l;
            }
            if (c == '"') return string();
            int from = i;
            while (i < s.length() && ",]} \n\r\t".indexOf(s.charAt(i)) < 0) i++;
            String w = s.substring(from, i);
            return w.equals("true") ? Boolean.TRUE : w.equals("false") ? Boolean.FALSE : w.equals("null") ? null : (Object) Double.valueOf(w);
        }

        private String string() {
            StringBuilder b = new StringBuilder();
            for (i++; s.charAt(i) != '"'; i++) {
                char c = s.charAt(i);
                if (c != '\\') { b.append(c); continue; }
                c = s.charAt(++i);
                if (c == 'u') { b.append((char) Integer.parseInt(s.substring(i + 1, i + 5), 16)); i += 4; }
                else b.append(c == 'n' ? '\n' : c == 't' ? '\t' : c == 'r' ? '\r' : c == 'b' ? '\b' : c == 'f' ? '\f' : c);
            }
            i++;
            return b.toString();
        }
    }
}
