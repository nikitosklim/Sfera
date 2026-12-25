package ru.sfera.panel;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.List;
import java.util.Map;

/**
 * Сетевой мост для панели на Сфере (на телефоне нет curl).
 *
 * Панель кладёт в папку файл «<ид>.req» из трёх строк: метод, адрес, тело (для POST — «ключ=значение&...»).
 * Мост выполняет запрос и пишет «<ид>.out» (тело ответа), а затем «<ид>.code» (код ответа; 0 — нет связи).
 * Cookie сессии (sfera_sid) хранится в «cookie.txt» в той же папке — так вход помнится между запусками;
 * отправляется он только на сам сайт Сферы (и на localhost для проверок), но не на GitHub и другие адреса.
 *
 * Загрузка файла: первая строка «DOWNLOAD», затем адрес, путь файла-результата, ожидаемая сумма SHA-256
 * (можно пусто) и, если нужно распаковать zip-архив, путь папки (иначе пусто). Пока файл качается,
 * «<ид>.progress» содержит «скачано/всего» в байтах; в «<ид>.out» — сообщение об ошибке (при успехе пусто).
 * Код ответа: 200 — готово, 0 — нет связи, 901 — сумма не сошлась, 902 — архив не распаковался, иначе код HTTP.
 */
public final class NetBridge {
    private final File dir;

    private NetBridge(File dir) {
        this.dir = dir;
    }

    public static void start(File dir) {
        dir.mkdirs();
        final NetBridge b = new NetBridge(dir);
        Thread t = new Thread(new Runnable() {
            @Override public void run() { b.loop(); }
        }, "sfera-net");
        t.setDaemon(true);
        t.start();
    }

    private void loop() {
        while (true) {
            try {
                File[] files = dir.listFiles();
                if (files != null) {
                    for (File f : files) {
                        if (f.getName().endsWith(".req") && !f.getName().equals("install.req")) {
                            handle(f);
                        }
                    }
                }
                Thread.sleep(120);
            } catch (InterruptedException e) {
                return;
            } catch (Throwable ignore) {
                // мост не должен падать из-за одного плохого запроса
            }
        }
    }

    private void handle(File req) {
        String name = req.getName();
        String id = name.substring(0, name.length() - 4);
        File running = new File(dir, id + ".run");
        if (!req.renameTo(running)) {
            return;
        }
        byte[] body = new byte[0];
        int code = 0;
        try {
            List<String> lines = Files.readAllLines(running.toPath(), StandardCharsets.UTF_8);
            String method = lines.size() > 0 ? lines.get(0).trim() : "GET";
            if (method.equals("DOWNLOAD")) {
                String[] result = download(id, lines);
                code = Integer.parseInt(result[0]);
                body = result[1].getBytes(StandardCharsets.UTF_8);
                finish(id, running, body, code);
                return;
            }
            String address = lines.size() > 1 ? lines.get(1).trim() : "";
            String data = lines.size() > 2 ? lines.get(2) : "";
            HttpURLConnection c = (HttpURLConnection) new URL(encodeAddress(address)).openConnection();
            c.setConnectTimeout(15000);
            c.setReadTimeout(30000);
            c.setRequestMethod(method);
            c.setRequestProperty("X-Sfera", "1");
            c.setRequestProperty("User-Agent", "Sfera-Android");
            String cookie = sendsCookie(address) ? readCookie() : "";
            if (cookie.length() > 0) {
                c.setRequestProperty("Cookie", "sfera_sid=" + cookie);
            }
            if (method.equals("POST")) {
                c.setDoOutput(true);
                c.setRequestProperty("Content-Type", "application/x-www-form-urlencoded");
                byte[] out = data.getBytes(StandardCharsets.UTF_8);
                c.setFixedLengthStreamingMode(out.length);
                OutputStream os = c.getOutputStream();
                os.write(out);
                os.close();
            }
            code = c.getResponseCode();
            InputStream in = code >= 400 ? c.getErrorStream() : c.getInputStream();
            if (in != null) {
                ByteArrayOutputStream buf = new ByteArrayOutputStream();
                byte[] chunk = new byte[8192];
                int n;
                while ((n = in.read(chunk)) > 0) {
                    buf.write(chunk, 0, n);
                }
                in.close();
                body = buf.toByteArray();
            }
            saveCookie(c.getHeaderFields());
            c.disconnect();
        } catch (Throwable e) {
            code = 0;
        }
        finish(id, running, body, code);
    }

    private void finish(String id, File running, byte[] body, int code) {
        try {
            FileOutputStream fo = new FileOutputStream(new File(dir, id + ".out"));
            fo.write(body);
            fo.close();
            File tmp = new File(dir, id + ".code.tmp");
            FileOutputStream fc = new FileOutputStream(tmp);
            fc.write(Integer.toString(code).getBytes(StandardCharsets.UTF_8));
            fc.close();
            tmp.renameTo(new File(dir, id + ".code"));
        } catch (Throwable ignore) {
        }
        running.delete();
    }

    /** Адреса вроде /файлы/имя.apk приходят с кириллицей: кодируем все не-ASCII знаки в %XX. */
    private static String encodeAddress(String address) {
        StringBuilder sb = new StringBuilder();
        for (byte b : address.getBytes(StandardCharsets.UTF_8)) {
            int v = b & 0xff;
            if (v > 32 && v < 127) {
                sb.append((char) v);
            } else {
                sb.append(String.format("%%%02X", v));
            }
        }
        return sb.toString();
    }

    private static boolean sendsCookie(String address) {
        try {
            String host = new URL(address).getHost();
            return host.equals("xn--80ajfm5aev7c8a.xn--p1ai") || host.equals("localhost") || host.equals("127.0.0.1");
        } catch (Throwable e) {
            return false;
        }
    }

    /** Скачивает файл, проверяет сумму, при необходимости распаковывает zip. Возвращает {код, сообщение}. */
    private String[] download(String id, List<String> lines) {
        String address = lines.size() > 1 ? lines.get(1).trim() : "";
        String target = lines.size() > 2 ? lines.get(2).trim() : "";
        String sum = lines.size() > 3 ? lines.get(3).trim().toLowerCase() : "";
        String unzipTo = lines.size() > 4 ? lines.get(4).trim() : "";
        if (address.length() == 0 || target.length() == 0) {
            return new String[] { "0", "пустой запрос" };
        }
        File out = new File(target);
        File part = new File(target + ".part");
        File parent = out.getParentFile();
        if (parent != null) {
            parent.mkdirs();
        }
        HttpURLConnection c = null;
        try {
            c = (HttpURLConnection) new URL(encodeAddress(address)).openConnection();
            c.setConnectTimeout(15000);
            c.setReadTimeout(30000);
            c.setRequestProperty("User-Agent", "Sfera-Android");
            if (sendsCookie(address)) {
                String cookie = readCookie();
                if (cookie.length() > 0) {
                    c.setRequestProperty("Cookie", "sfera_sid=" + cookie);
                }
            }
            int code = c.getResponseCode();
            if (code != 200) {
                return new String[] { Integer.toString(code), "ответ сервера " + code };
            }
            long total = c.getContentLengthLong();
            java.security.MessageDigest md = java.security.MessageDigest.getInstance("SHA-256");
            InputStream in = c.getInputStream();
            FileOutputStream fo = new FileOutputStream(part);
            long done = 0;
            long lastReport = 0;
            try {
                byte[] chunk = new byte[65536];
                int n;
                while ((n = in.read(chunk)) > 0) {
                    fo.write(chunk, 0, n);
                    md.update(chunk, 0, n);
                    done += n;
                    long now = System.currentTimeMillis();
                    if (now - lastReport > 200) {
                        lastReport = now;
                        writeProgress(id, done, total);
                    }
                }
            } finally {
                fo.close();
                in.close();
            }
            writeProgress(id, done, total > 0 ? total : done);
            if (total > 0 && done != total) {
                part.delete();
                return new String[] { "0", "загрузка оборвалась" };
            }
            if (sum.length() > 0) {
                StringBuilder hex = new StringBuilder();
                for (byte b : md.digest()) {
                    hex.append(String.format("%02x", b));
                }
                if (!hex.toString().equals(sum)) {
                    part.delete();
                    return new String[] { "901", "контрольная сумма не сошлась" };
                }
            }
            out.delete();
            if (!part.renameTo(out)) {
                return new String[] { "0", "не удалось сохранить файл" };
            }
            if (unzipTo.length() > 0) {
                try {
                    unzip(out, new File(unzipTo));
                } catch (Throwable e) {
                    return new String[] { "902", "архив не распаковался: " + e };
                }
                out.delete();
            }
            return new String[] { "200", "" };
        } catch (Throwable e) {
            part.delete();
            return new String[] { "0", "нет связи: " + e };
        } finally {
            if (c != null) {
                c.disconnect();
            }
        }
    }

    private void writeProgress(String id, long done, long total) {
        try {
            File tmp = new File(dir, id + ".progress.tmp");
            FileOutputStream fo = new FileOutputStream(tmp);
            fo.write((done + "/" + total).getBytes(StandardCharsets.UTF_8));
            fo.close();
            tmp.renameTo(new File(dir, id + ".progress"));
        } catch (Throwable ignore) {
        }
    }

    /** Распаковка zip в чистую папку; пути вне папки (zip-slip) отвергаются. */
    private static void unzip(File zip, File to) throws java.io.IOException {
        deleteTree(to);
        to.mkdirs();
        String base = to.getCanonicalPath() + File.separator;
        java.util.zip.ZipInputStream zin = new java.util.zip.ZipInputStream(new java.io.BufferedInputStream(new java.io.FileInputStream(zip)));
        try {
            java.util.zip.ZipEntry e;
            byte[] chunk = new byte[65536];
            while ((e = zin.getNextEntry()) != null) {
                File f = new File(to, e.getName());
                if (!f.getCanonicalPath().startsWith(base)) {
                    throw new java.io.IOException("недопустимый путь в архиве: " + e.getName());
                }
                if (e.isDirectory()) {
                    f.mkdirs();
                    continue;
                }
                f.getParentFile().mkdirs();
                FileOutputStream fo = new FileOutputStream(f);
                try {
                    int n;
                    while ((n = zin.read(chunk)) > 0) {
                        fo.write(chunk, 0, n);
                    }
                } finally {
                    fo.close();
                }
                f.setExecutable(true, false);
                f.setReadable(true, false);
            }
        } finally {
            zin.close();
        }
    }

    private static void deleteTree(File f) {
        File[] kids = f.listFiles();
        if (kids != null) {
            for (File k : kids) {
                deleteTree(k);
            }
        }
        f.delete();
    }

    private String readCookie() {
        try {
            File f = new File(dir, "cookie.txt");
            if (f.exists()) {
                return new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8).trim();
            }
        } catch (Throwable ignore) {
        }
        return "";
    }

    private void saveCookie(Map<String, List<String>> headers) {
        List<String> set = headers.get("Set-Cookie");
        if (set == null) {
            return;
        }
        for (String line : set) {
            if (line.startsWith("sfera_sid=")) {
                String value = line.substring("sfera_sid=".length());
                int end = value.indexOf(';');
                if (end >= 0) {
                    value = value.substring(0, end);
                }
                File f = new File(dir, "cookie.txt");
                try {
                    if (value.length() == 0) {
                        f.delete();
                    } else {
                        FileOutputStream fo = new FileOutputStream(f);
                        fo.write(value.getBytes(StandardCharsets.UTF_8));
                        fo.close();
                    }
                } catch (Throwable ignore) {
                }
            }
        }
    }

    /** Для проверки на компьютере: java -cp . ru.sfera.panel.NetBridge <папка>. */
    public static void main(String[] args) throws Exception {
        start(new File(args[0]));
        Thread.sleep(Long.MAX_VALUE);
    }
}
