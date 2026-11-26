#pragma once
#include <cstdint>
#include <cstring>
#include <cmath>

static uint32_t bits(float f){uint32_t u;std::memcpy(&u,&f,4);return u;}
static float number(uint32_t u){float f;std::memcpy(&f,&u,4);return f;}
extern "C" unsigned qwen_fp_mul(unsigned a,unsigned b){return bits(number(a)*number(b));}
extern "C" unsigned qwen_fp_add(unsigned a,unsigned b){return bits(number(a)+number(b));}
extern "C" unsigned qwen_fp_div(unsigned a,unsigned b){return bits(number(a)/number(b));}
extern "C" unsigned qwen_fp_exp(unsigned a){return bits(std::exp(number(a)));}
extern "C" unsigned qwen_fp_rsqrt(unsigned a){return bits(1.0f/std::sqrt(number(a)));}
extern "C" unsigned qwen_fp_log(unsigned a){return bits(std::log(number(a)));}
extern "C" double qwen_fp_to_real(unsigned a){return number(a);}
extern "C" unsigned qwen_fp_from_real(double a){return bits(float(a));}
