#include <jni.h>
#include <android/log.h>
#include <stdio.h>
#include <string.h>

#define TAG "jni-hello"

__attribute__((visibility("default")))
JNIEXPORT jstring JNICALL
Java_team_sr_jnihello_Native_greet(JNIEnv *env, jclass cls, jstring who) {
    (void)cls;
    const char *s = (*env)->GetStringUTFChars(env, who, NULL);
    char buf[256];
    snprintf(buf, sizeof(buf), "hello, %s", s ? s : "(null)");
    __android_log_print(ANDROID_LOG_INFO, TAG, "%s", buf);
    (*env)->ReleaseStringUTFChars(env, who, s);
    return (*env)->NewStringUTF(env, buf);
}

__attribute__((visibility("default")))
JNIEXPORT jint JNICALL
JNI_OnLoad(JavaVM *vm, void *reserved) {
    (void)vm;
    (void)reserved;
    return JNI_VERSION_1_6;
}
