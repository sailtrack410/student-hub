package com.studenthub.modules.appversion;

final class ApkFixtures {
    static byte[] read(String name) {
        try (var input = ApkFixtures.class.getResourceAsStream("/apk/" + name + ".apk")) {
            if (input == null) throw new IllegalArgumentException("Missing APK fixture: " + name);
            return input.readAllBytes();
        } catch (java.io.IOException exception) { throw new IllegalStateException(exception); }
    }
}
