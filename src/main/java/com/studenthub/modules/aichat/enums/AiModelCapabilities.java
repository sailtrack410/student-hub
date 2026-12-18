package com.studenthub.modules.aichat.enums;

import com.studenthub.modules.aichat.entity.AiModelEntity;

import java.util.Arrays;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

/** 多功能使用显式标签持久化；stream/audio 等技术标签不等同于对话/转写功能。 */
public final class AiModelCapabilities {
    private AiModelCapabilities() { }

    public static List<String> typesOf(AiModelEntity model) {
        Set<String> caps = tags(model.getCapabilities());
        return Arrays.stream(AiModelType.values())
                .filter(type -> type.name().equals(model.getModelType()) || caps.contains(tag(type.name())))
                .map(Enum::name).toList();
    }

    public static boolean supports(AiModelEntity model, String type) {
        return typesOf(model).contains(type);
    }

    public static void assign(AiModelEntity model, List<String> selected) {
        List<String> types = Arrays.stream(AiModelType.values()).map(Enum::name)
                .filter(selected::contains).toList();
        if (types.isEmpty() || !types.containsAll(selected)) {
            throw new IllegalArgumentException("请选择有效的模型功能");
        }
        Set<String> caps = tags(model.getCapabilities());
        for (AiModelType type : AiModelType.values()) caps.remove(tag(type.name()));
        caps.remove("audio");
        for (String type : types) caps.add(tag(type));
        if (types.contains("ASR") || types.contains("TTS")) caps.add("audio");
        model.setCapabilities(String.join(",", caps));
        if (!types.contains(model.getModelType())) model.setModelType(types.get(0));
    }

    private static String tag(String type) {
        return type.toLowerCase(Locale.ROOT);
    }

    private static Set<String> tags(String capabilities) {
        Set<String> tags = new LinkedHashSet<>();
        if (capabilities != null) {
            Arrays.stream(capabilities.split(",")).map(String::trim)
                    .filter(value -> !value.isEmpty()).forEach(tags::add);
        }
        return tags;
    }
}
