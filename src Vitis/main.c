/* main.c - buzzer_ip tren MicroBlaze (Vitis 2022.2)
 *  - Ngat (AXI INTC): buzzer_ip bao het bai bang ngat 'irq' (khong can polling)
 *  - Phat bai khong chan: van nhan phim UART / nut nhan khi dang phat; dung, tam dung, doi am luong ngay
 *  - AXI GPIO: BTN0 phat bai chon bang SW[1:0], BTN1 tam dung/tiep tuc, BTN2 dung, BTN3 doi am luong; SW3 = nhanh x1,5
 *  - Menu UART (9600 hoac toc do ban da cau hinh trong AXI Uartlite)
 */
#include <stdio.h>
#include "xparameters.h"
#include "xil_printf.h"
#include "xil_exception.h"
#include "xstatus.h"
#include "xintc.h"
#include "xuartlite_l.h"
#include "sleep.h"
#include "buzzer_ip.h"

/* ================= Ten macro trong xparameters.h (kiem tra neu bao loi) ================= */
#if defined(XPAR_BUZZER_IP_0_S00_AXI_BASEADDR)
#define BZ_BASE XPAR_BUZZER_IP_0_S00_AXI_BASEADDR
#elif defined(XPAR_BUZZER_IP_0_BASEADDR)
#define BZ_BASE XPAR_BUZZER_IP_0_BASEADDR
#else
#error "Khong thay base address cua buzzer_ip trong xparameters.h"
#endif

#if defined(XPAR_AXI_UARTLITE_0_BASEADDR)
#define UART_BASE XPAR_AXI_UARTLITE_0_BASEADDR
#elif defined(XPAR_UARTLITE_0_BASEADDR)
#define UART_BASE XPAR_UARTLITE_0_BASEADDR
#else
#error "Khong thay base address cua AXI Uartlite trong xparameters.h"
#endif

#if defined(XPAR_AXI_GPIO_0_BASEADDR)
#define GPIO_BASE XPAR_AXI_GPIO_0_BASEADDR
#elif defined(XPAR_GPIO_0_BASEADDR)
#define GPIO_BASE XPAR_GPIO_0_BASEADDR
#else
#error "Khong thay base address cua AXI GPIO trong xparameters.h"
#endif
#define GPIO_DATA1 0x00      /* kenh 1: BTN (4 bit) */
#define GPIO_DATA2 0x08      /* kenh 2: SW  (4 bit) - can bat Dual Channel trong IP GPIO */

#if defined(XPAR_INTC_0_DEVICE_ID)
#define INTC_DEV_ID XPAR_INTC_0_DEVICE_ID
#elif defined(XPAR_AXI_INTC_0_DEVICE_ID)
#define INTC_DEV_ID XPAR_AXI_INTC_0_DEVICE_ID
#else
#error "Khong thay DEVICE_ID cua AXI INTC trong xparameters.h"
#endif

/* So thu tu ngat cua buzzer_ip tren AXI INTC. Neu ban noi irq vao intr[0] thi la 0. */
#if defined(BZ_IRQ_ID)
#elif defined(XPAR_INTC_0_BUZZER_IP_0_IRQ_VEC_ID)
#define BZ_IRQ_ID XPAR_INTC_0_BUZZER_IP_0_IRQ_VEC_ID
#elif defined(XPAR_INTC_0_BUZZER_IP_0_VEC_ID)
#define BZ_IRQ_ID XPAR_INTC_0_BUZZER_IP_0_VEC_ID
#elif defined(XPAR_AXI_INTC_0_BUZZER_IP_0_IRQ_INTR)
#define BZ_IRQ_ID XPAR_AXI_INTC_0_BUZZER_IP_0_IRQ_INTR
#else
#define BZ_IRQ_ID 0
#warning "Khong thay macro ngat cua buzzer_ip, dang dung BZ_IRQ_ID = 0 (irq noi vao intr[0])"
#endif

/* ================= Not nhac ================= */
#define C4 262
#define D4 294
#define E4 330
#define F4 349
#define G4 392
#define A4 440
#define B4 494
#define C5 523
#define D5 587
#define E5 659
#define F5 698
#define G5 784
#define R0 0
#define Q  400
#define H  800
#define DQ 600
#define E8 200
#define S1 300
#define S2 100

static const bz_note_t twinkle[] = {
    {C4,Q},{C4,Q},{G4,Q},{G4,Q},{A4,Q},{A4,Q},{G4,H},
    {F4,Q},{F4,Q},{E4,Q},{E4,Q},{D4,Q},{D4,Q},{C4,H},
    {G4,Q},{G4,Q},{F4,Q},{F4,Q},{E4,Q},{E4,Q},{D4,H},
    {G4,Q},{G4,Q},{F4,Q},{F4,Q},{E4,Q},{E4,Q},{D4,H},
    {C4,Q},{C4,Q},{G4,Q},{G4,Q},{A4,Q},{A4,Q},{G4,H},
    {F4,Q},{F4,Q},{E4,Q},{E4,Q},{D4,Q},{D4,Q},{C4,H},
};
static const bz_note_t ode[] = {
    {E4,Q},{E4,Q},{F4,Q},{G4,Q},{G4,Q},{F4,Q},{E4,Q},{D4,Q},{C4,Q},{C4,Q},{D4,Q},{E4,Q},{E4,DQ},{D4,E8},{D4,H},
    {E4,Q},{E4,Q},{F4,Q},{G4,Q},{G4,Q},{F4,Q},{E4,Q},{D4,Q},{C4,Q},{C4,Q},{D4,Q},{E4,Q},{D4,DQ},{C4,E8},{C4,H},
};
static const bz_note_t chuc_mung_sinh_nhat[] = {
    {G4,S1},{G4,S2},{A4,Q},{G4,Q},{C5,Q},{B4,H},
    {G4,S1},{G4,S2},{A4,Q},{G4,Q},{D5,Q},{C5,H},
    {G4,S1},{G4,S2},{G5,Q},{E5,Q},{C5,Q},{B4,Q},{A4,H},
    {F5,S1},{F5,S2},{E5,Q},{C5,Q},{D5,Q},{C5,H},
};
/* Bai Viet cua ban: python scripts/song2rom.py songs/bai_cua_ban.txt --bpm 100 --c  roi dan vao day */
static const bz_note_t bai_cua_ban[] = { {R0,100}, };

typedef struct { const char *name; const bz_note_t *notes; int n; } song_t;
#define N(a) ((int)(sizeof(a)/sizeof((a)[0])))
static const song_t songs[] = {
    {"Twinkle Twinkle Little Star",   twinkle,             N(twinkle)},
    {"Ode to Joy",                    ode,                 N(ode)},
    {"Chuc mung sinh nhat",           chuc_mung_sinh_nhat, N(chuc_mung_sinh_nhat)},
    {"Bai Viet cua ban (them o day)", bai_cua_ban,         N(bai_cua_ban)},
};

/* ================= Trang thai ================= */
static XIntc intc;
static volatile u32 song_done = 0;     /* ISR dat, main xoa */
static volatile u32 irq_count = 0;     /* so lan ngat da nhan (de bao cao) */

static const song_t *cur = 0;
static int  cur_i = 0, playing = 0, paused = 0;
static u32  tempo_pct = 100, run_tempo = 100;
static const u8 duty_tab[4] = {128, 96, 64, 32};
static u8   duty = 128;

/* Luon giu bit IRQ_EN trong CTRL */
static void ctrl(u32 v) { Xil_Out32(BZ_BASE + BZ_CTRL, v | BZ_CTRL_IRQ_EN); }

/* ================= ISR ================= */
static void bz_isr(void *ref)
{
    (void)ref;
    u32 st = Xil_In32(BZ_BASE + BZ_STATUS);
    if (st & BZ_ST_DONE) {
        Xil_Out32(BZ_BASE + BZ_STATUS, BZ_ST_DONE);   /* W1C: xoa nguon ngat */
        irq_count++;
        song_done = 1;
    }
}

static int setup_interrupts(void)
{
    int s = XIntc_Initialize(&intc, INTC_DEV_ID);
    if (s != XST_SUCCESS) return s;
    s = XIntc_Connect(&intc, BZ_IRQ_ID, (XInterruptHandler)bz_isr, NULL);
    if (s != XST_SUCCESS) return s;
    s = XIntc_Start(&intc, XIN_REAL_MODE);
    if (s != XST_SUCCESS) return s;
    XIntc_Enable(&intc, BZ_IRQ_ID);
    Xil_ExceptionInit();
    Xil_ExceptionRegisterHandler(XIL_EXCEPTION_ID_INT, (Xil_ExceptionHandler)XIntc_InterruptHandler, &intc);
    Xil_ExceptionEnable();
    return XST_SUCCESS;
}

/* ================= Dieu khien phat nhac ================= */
static u16 scaled(u16 ms)
{
    u32 d = (u32)ms * 100u / run_tempo;
    return (d > 65535u) ? 65535u : (u16)d;
}

/* Nap not vao FIFO cho den khi day (goi lai trong vong lap chinh de nap tiep bai dai) */
static void push_more(void)
{
    while (playing && cur_i < cur->n) {
        if (bz_push(BZ_BASE, cur->notes[cur_i].freq_hz, scaled(cur->notes[cur_i].dur_ms)) != 0) break;
        cur_i++;
    }
}

static void stop_song(void)
{
    ctrl(BZ_CTRL_FIFO_CLR);            /* EN = 0 + xoa FIFO */
    playing = 0; paused = 0; song_done = 0;
}

static void start_song(int idx, u32 tempo)
{
    if (idx < 0 || idx >= N(songs)) return;
    stop_song();
    cur = &songs[idx]; cur_i = 0; run_tempo = tempo;
    Xil_Out32(BZ_BASE + BZ_GAP_MS, 30);
    Xil_Out32(BZ_BASE + BZ_DUTY, duty);
    Xil_Out32(BZ_BASE + BZ_STATUS, BZ_ST_DONE);   /* xoa co DONE cu truoc khi bat ngat */
    playing = 1;
    push_more();
    ctrl(BZ_CTRL_EN | BZ_CTRL_MELODY);
    xil_printf("Dang phat: %s (tempo %d%%, duty %d)\r\n", cur->name, (int)run_tempo, (int)duty);
}

static void toggle_pause(void)
{
    if (!playing) return;
    paused = !paused;
    ctrl(BZ_CTRL_EN | BZ_CTRL_MELODY | (paused ? BZ_CTRL_PAUSE : 0));
    xil_printf(paused ? "Tam dung\r\n" : "Tiep tuc\r\n");
}

static void set_duty(u8 d)
{
    duty = d;
    Xil_Out32(BZ_BASE + BZ_DUTY, duty);            /* co hieu luc ngay khi dang phat */
    xil_printf("duty=%d\r\n", (int)duty);
}

static void beep(u16 f, u32 ms)
{
    if (playing) stop_song();
    Xil_Out32(BZ_BASE + BZ_TONE_FREQ, f);
    Xil_Out32(BZ_BASE + BZ_DUTY, duty);
    ctrl(BZ_CTRL_EN);                               /* mode TONE */
    usleep(ms * 1000u);
    ctrl(BZ_CTRL_FIFO_CLR);
}

static void print_menu(void)
{
    xil_printf("\r\n===== buzzer_ip (ngat + GPIO) =====\r\n");
    for (int k = 0; k < N(songs); k++) xil_printf(" %d : %s\r\n", k + 1, songs[k].name);
    xil_printf(" x : dung       p : tam dung / tiep tuc\r\n");
    xil_printf(" b : bip 1 kHz  s : quet  tan so 262-523 Hz\r\n");
    xil_printf(" + / - : am luong (duty=%d)   f / g : nhanh / cham (tempo=%d%%)\r\n", (int)duty, (int)tempo_pct);
    xil_printf(" i : trang thai IP + so lan ngat    m : menu\r\n");
    xil_printf(" Nut: BTN0 phat bai SW[1:0]+1, BTN1 tam dung, BTN2 dung, BTN3 doi am luong, SW3 = nhanh\r\n> ");
}

static void print_status(void)
{
    u32 st = Xil_In32(BZ_BASE + BZ_STATUS);
    xil_printf("STATUS=0x%08x  busy=%d empty=%d full=%d done=%d active=%d fifo=%d  cur_freq=%d Hz  irq_count=%d\r\n",
               (unsigned)st, (int)(st & 1), (int)((st >> 1) & 1), (int)((st >> 2) & 1), (int)((st >> 3) & 1),
               (int)((st >> 4) & 1), (int)((st >> 8) & 0xFF),
               (int)(Xil_In32(BZ_BASE + BZ_CUR_FREQ) & 0xFFFF), (int)irq_count);
}

static void handle_key(char c)
{
    if (c >= '1' && c < '1' + N(songs)) { start_song(c - '1', tempo_pct); return; }
    switch (c) {
    case 'x': if (playing) { stop_song(); xil_printf("Da dung\r\n"); } break;
    case 'p': toggle_pause(); break;
    case 'b': beep(1000, 500); break;
    case 's': for (u16 f = 262; f <= 523; f += 13) beep(f, 40); break;
    case '+': set_duty(duty <= 112 ? duty + 16 : 128); break;
    case '-': set_duty(duty >= 32 ? duty - 16 : 16); break;
    case 'f': if (tempo_pct < 300) tempo_pct += 10; xil_printf("tempo=%d%% (ap dung tu bai sau)\r\n", (int)tempo_pct); break;
    case 'g': if (tempo_pct > 40)  tempo_pct -= 10; xil_printf("tempo=%d%% (ap dung tu bai sau)\r\n", (int)tempo_pct); break;
    case 'i': print_status(); break;
    case 'm': print_menu(); return;
    case '\r': case '\n': return;
    default: xil_printf("Phim khong hop le (bam m de xem menu)\r\n");
    }
    xil_printf("> ");
}

/* ================= Nut nhan / cong tac (AXI GPIO) ================= */
static void poll_gpio(void)
{
    static u32 prev = 0;
    u32 btn = Xil_In32(GPIO_BASE + GPIO_DATA1) & 0xF;
    u32 pressed = btn & ~prev;
    prev = btn;
    if (!pressed) return;

    usleep(30000);                                   /* chong doi phim */
    prev = Xil_In32(GPIO_BASE + GPIO_DATA1) & 0xF;
    u32 sw = Xil_In32(GPIO_BASE + GPIO_DATA2) & 0xF;

    if (pressed & 1) start_song(sw & 3, (sw & 8) ? 150 : tempo_pct);
    if (pressed & 2) toggle_pause();
    if (pressed & 4) { if (playing) { stop_song(); xil_printf("Da dung (BTN2)\r\n"); } }
    if (pressed & 8) {
        int k = 0;
        while (k < 3 && duty_tab[k] != duty) k++;
        set_duty(duty_tab[(k + 1) & 3]);
    }
    xil_printf("> ");
}

int main(void)
{
    xil_printf("\r\nbuzzer_ip ID = 0x%08x (mong doi 0x425A0100)\r\n", (unsigned)Xil_In32(BZ_BASE + BZ_ID));
    ctrl(BZ_CTRL_FIFO_CLR);
    int s = setup_interrupts();
    if (s != XST_SUCCESS) xil_printf("LOI khoi tao ngat (%d): kiem tra AXI INTC va dau noi irq\r\n", s);
    else xil_printf("Ngat da bat (AXI INTC, vec %d)\r\n", (int)BZ_IRQ_ID);
    print_menu();

    for (;;) {
        if (!XUartLite_IsReceiveEmpty(UART_BASE)) handle_key((char)XUartLite_RecvByte(UART_BASE));
        poll_gpio();
        if (playing) push_more();                    /* bai dai: nap them khi FIFO con cho */
        if (song_done) {                             /* co do ISR dat khi buzzer_ip bao het bai */
            song_done = 0;
            if (playing && cur_i >= cur->n) {
                playing = 0; paused = 0;
                ctrl(0);
                xil_printf("[IRQ] Het bai: %s  (tong so lan ngat: %d)\r\n> ", cur->name, (int)irq_count);
            }
        }
    }
    return 0;
}
