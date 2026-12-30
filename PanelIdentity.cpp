#include "PanelIdentity.h"
#include <cstdint>
#include <cstdlib>
#include <cstring>
#ifdef __APPLE__
#include <CommonCrypto/CommonDigest.h>
#else
#include <openssl/sha.h>
#endif
static volatile const char kTitle[] __attribute__((used))="FFVN Panel 1.135.1";
static volatile const char kChannel[] __attribute__((used))="https://t.me/Aihacam";
static const uint8_t kSeal[32]={0x5a,0xda,0x22,0xef,0x06,0x77,0xd4,0x14,0xaa,0x3f,0x07,0xa7,0xbf,0x17,0xf5,0x66,0x28,0x68,0xd5,0xde,0x49,0xd5,0x81,0xe7,0xc5,0xd3,0x13,0x63,0x9f,0x87,0x8f,0x48};
void PanelVerifyIdentity() {
    uint8_t bytes[sizeof(kTitle)+sizeof(kChannel)],digest[32];
    for(size_t i=0;i<sizeof(kTitle);++i)bytes[i]=kTitle[i];
    for(size_t i=0;i<sizeof(kChannel);++i)bytes[sizeof(kTitle)+i]=kChannel[i];
#ifdef __APPLE__
    CC_SHA256(bytes,sizeof(bytes),digest);
#else
    SHA256(bytes,sizeof(bytes),digest);
#endif
    if(std::memcmp(digest,kSeal,sizeof(digest))) std::abort();
}
const char* PanelTitle(){PanelVerifyIdentity();return const_cast<const char*>(kTitle);}
const char* PanelChannel(){PanelVerifyIdentity();return const_cast<const char*>(kChannel);}
