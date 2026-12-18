package com.studenthub.modules.study;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.junit.jupiter.api.Assertions.*;
@SpringBootTest(properties={"spring.datasource.url=jdbc:h2:mem:studyprobe;MODE=MySQL;DB_CLOSE_DELAY=-1","studenthub.jw.schedule-sync-enabled=false"})
@AutoConfigureMockMvc @ActiveProfiles("test")
class StudyRouteProbeTest {
 @Autowired MockMvc mvc; @Autowired ObjectMapper json;
 @Test void observeStudyRoutesWithSameAuthenticatedInput() throws Exception {
  var login=mvc.perform(post("/api/common/auth/login").contentType("application/json").content("{\"username\":\"requester\",\"password\":\"DevOnly123!\"}")).andReturn().getResponse();
  assertEquals(200,login.getStatus());
  String token=json.readTree(login.getContentAsString()).path("data").path("accessToken").asText();
  for(String path:new String[]{"/api/app/study/plans","/api/app/study/todos","/api/app/study/exams"}) {
   var res=mvc.perform(get(path).header("Authorization","Bearer "+token)).andReturn().getResponse();
   System.out.println("STUDY_PROBE "+path+" HTTP="+res.getStatus()+" BODY="+res.getContentAsString());
   assertEquals(path.endsWith("exams")?401:200,res.getStatus());
  }
 }
}
