package com.studenthub.modules.study;
import java.time.Clock;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
@Configuration
public class StudyConfiguration {
    @Bean("studyClock") public Clock studyClock() { return Clock.systemUTC(); }
}
