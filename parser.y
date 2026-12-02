/* parser.y - Analizador sintáctico y semántico de SlimC (Bison) */

%code requires {
#include "tabla_simbolos.h"

/* Lista de tipos de los argumentos de una llamada */
typedef struct {
    int   n;
    int   cap;
    Tipo *tipos;
} Args;

/* Lista de parámetros de una definición de función */
typedef struct {
    int   n;
    char *nombres[MAX_PARAMS];
    Tipo  tipos[MAX_PARAMS];
    int   lineas[MAX_PARAMS];
} Params;
}

%code {
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int  yylex(void);
void yyerror(const char *msg);
extern FILE *yyin;

/* ------------------------------------------------------------------ */
/*  Estado semántico                                                   */
/* ------------------------------------------------------------------ */
static char        ambito_actual[128] = "global";
static Tipo        tipo_funcion_actual = T_INT;
static const char *cond_ctx = NULL;      /* "if" / "while" mientras se analiza una condición */

/* ---------------------------- Utilidades de tipos ---------------------------- */

/* ¿Se puede asignar un valor de tipo 'origen' a algo de tipo 'destino'? */
static int compatible(Tipo destino, Tipo origen) {
    if (destino == T_ERROR || origen == T_ERROR) return 1;   /* evita errores en cascada */
    if (destino == T_INT)    return origen == T_INT;
    if (destino == T_DOUBLE) return origen == T_INT || origen == T_DOUBLE;
    return destino == origen;
}

static Tipo tipo_aritmetico(Tipo a, Tipo b, int linea) {
    if (a == T_ERROR || b == T_ERROR) return T_ERROR;
    if (a == T_STRING || b == T_STRING) {
        error_semantico(linea, "operación no válida con una cadena de caracteres.");
        return T_ERROR;
    }
    return (a == T_DOUBLE || b == T_DOUBLE) ? T_DOUBLE : T_INT;
}

static Tipo tipo_logico(Tipo a, Tipo b, int linea) {
    if (tipo_aritmetico(a, b, linea) == T_ERROR) return T_ERROR;
    return T_INT;
}

/* ---------------------------- Listas auxiliares ---------------------------- */

static Args *args_nuevo(void) {
    Args *a = calloc(1, sizeof(Args));
    return a;
}

static void args_agregar(Args *a, Tipo t) {
    if (a->n == a->cap) {
        a->cap = a->cap ? a->cap * 2 : 4;
        a->tipos = realloc(a->tipos, a->cap * sizeof(Tipo));
    }
    a->tipos[a->n++] = t;
}

static void args_liberar(Args *a) {
    if (!a) return;
    free(a->tipos);
    free(a);
}

static Params *params_nuevo(void) {
    return calloc(1, sizeof(Params));
}

static void params_agregar(Params *p, Tipo t, char *nombre, int linea) {
    if (p->n >= MAX_PARAMS) {
        error_semantico(linea, "demasiados parámetros (máximo %d).", MAX_PARAMS);
        free(nombre);
        return;
    }
    p->tipos[p->n]   = t;
    p->nombres[p->n] = nombre;
    p->lineas[p->n]  = linea;
    p->n++;
}

static void params_liberar(Params *p) {
    int i;
    if (!p) return;
    for (i = 0; i < p->n; i++) free(p->nombres[i]);
    free(p);
}

/* ---------------------------- Declaraciones ---------------------------- */

static void redeclarado(const char *nombre, const char *ambito, int linea) {
    Simbolo *s = ts_buscar_en_ambito(nombre, ambito);
    if (s && s->clase == C_MACRO)
        error_semantico(linea, "macro '%s' ya definida.", nombre);
    else
        error_semantico(linea, "símbolo '%s' ya declarado en el ámbito '%s'.", nombre, ambito);
}

/* Declara variable o constante (local o global según ambito_actual). */
static void declarar(char *nombre, Tipo tipo, Clase clase, int tiene_init, Tipo tipo_init, int linea) {
    if (tiene_init && !compatible(tipo, tipo_init))
        error_semantico(linea, "tipo incompatible en la inicialización de '%s' (se esperaba '%s', se recibió '%s').",
                        nombre, nombre_tipo(tipo), nombre_tipo(tipo_init));
    if (ts_buscar_en_ambito(nombre, ambito_actual))
        redeclarado(nombre, ambito_actual, linea);
    else
        ts_insertar(nombre, clase, tipo, ambito_actual, 0, clase == C_CONSTANTE);
    free(nombre);
}

static void definir_macro(char *nombre, Tipo tipo, int linea) {
    if (ts_buscar_en_ambito(nombre, "global"))
        redeclarado(nombre, "global", linea);
    else
        ts_insertar(nombre, C_MACRO, tipo, "global", 0, 1);
    free(nombre);
}

static void incluir_libreria(char *lib) {
    if (strcmp(lib, "<stdio.h>") == 0 && !ts_buscar_en_ambito("printf", "global"))
        ts_insertar("printf", C_FUNCION, T_INT, "global", -1, 0);   /* variádica */
    free(lib);
}

static void iniciar_funcion(char *nombre, Tipo tipo, Params *p, int linea) {
    int i;
    Simbolo *f = NULL;
    if (ts_buscar_en_ambito(nombre, "global")) {
        redeclarado(nombre, "global", linea);
        snprintf(ambito_actual, sizeof ambito_actual, "%s(duplicada)", nombre);
    } else {
        f = ts_insertar(nombre, C_FUNCION, tipo, "global", p->n, 0);
        for (i = 0; i < p->n; i++) f->param_tipos[i] = p->tipos[i];
        snprintf(ambito_actual, sizeof ambito_actual, "%s", nombre);
    }
    tipo_funcion_actual = tipo;
    for (i = 0; i < p->n; i++) {
        if (ts_buscar_en_ambito(p->nombres[i], ambito_actual))
            redeclarado(p->nombres[i], ambito_actual, p->lineas[i]);
        else
            ts_insertar(p->nombres[i], C_PARAMETRO, p->tipos[i], ambito_actual, 0, 0);
    }
    free(nombre);
    params_liberar(p);
}

static void terminar_funcion(void) {
    snprintf(ambito_actual, sizeof ambito_actual, "global");
}

/* ---------------------------- Expresiones ---------------------------- */

static Tipo usar_variable(char *nombre, int linea) {
    Tipo t;
    Simbolo *s = ts_buscar_visible(nombre, ambito_actual);
    if (!s) {
        if (cond_ctx)
            error_semantico(linea, "variable '%s' no declarada en condición '%s'.", nombre, cond_ctx);
        else
            error_semantico(linea, "variable '%s' no declarada en el ámbito actual.", nombre);
        t = T_ERROR;
    } else if (s->clase == C_FUNCION) {
        error_semantico(linea, "'%s' es una función; debe llamarse con paréntesis.", nombre);
        t = T_ERROR;
    } else {
        t = s->tipo;
    }
    free(nombre);
    return t;
}

static Tipo verificar_llamada(char *nombre, Args *a, int linea) {
    Tipo ret = T_ERROR;
    int i;
    Simbolo *s = ts_buscar_funcion(nombre);
    if (!s) {
        error_semantico(linea, "función '%s' no declarada.", nombre);
    } else {
        ret = s->tipo;
        if (s->aridad >= 0) {
            if (a->n != s->aridad) {
                error_semantico(linea, "la función '%s' espera %d argumento(s), pero recibió %d.",
                                nombre, s->aridad, a->n);
            } else {
                for (i = 0; i < a->n; i++)
                    if (!compatible(s->param_tipos[i], a->tipos[i]))
                        error_semantico(linea,
                            "tipo incompatible en argumento %d de '%s' (se esperaba '%s', se recibió '%s').",
                            i + 1, nombre, nombre_tipo(s->param_tipos[i]), nombre_tipo(a->tipos[i]));
            }
        }
    }
    free(nombre);
    args_liberar(a);
    return ret;
}

/* ---------------------------- Sentencias ---------------------------- */

static void asignar(char *nombre, Tipo tipo_expr, int linea) {
    Simbolo *s = ts_buscar_visible(nombre, ambito_actual);
    if (!s) {
        error_semantico(linea, "variable '%s' no declarada en el ámbito actual.", nombre);
    } else if (s->clase == C_CONSTANTE || s->clase == C_MACRO) {
        error_semantico(linea, "no se puede asignar un valor a la constante '%s'.", nombre);
    } else if (s->clase == C_FUNCION) {
        error_semantico(linea, "'%s' es una función y no puede recibir una asignación.", nombre);
    } else if (!compatible(s->tipo, tipo_expr)) {
        error_semantico(linea, "tipo incompatible en la asignación a '%s' (se esperaba '%s', se recibió '%s').",
                        nombre, nombre_tipo(s->tipo), nombre_tipo(tipo_expr));
    }
    free(nombre);
}

static void verificar_condicion(Tipo t, const char *sentencia, int linea) {
    if (t == T_STRING)
        error_semantico(linea, "la condición de '%s' debe ser una expresión numérica (int o double).", sentencia);
}

static void verificar_retorno(Tipo t, int linea) {
    if (!compatible(tipo_funcion_actual, t))
        error_semantico(linea, "tipo de retorno incompatible en la función '%s' (se esperaba '%s', se recibió '%s').",
                        ambito_actual, nombre_tipo(tipo_funcion_actual), nombre_tipo(t));
}
}

%locations
%define parse.error verbose

%union {
    int     ival;
    double  dval;
    char   *str;
    Tipo    tipo;
    Args   *args;
    Params *params;
}

%token <str>  ID          "identificador"
%token <str>  LIBNAME     "librería"
%token <str>  STRING_LIT  "cadena"
%token <ival> INT_LIT     "constante entera"
%token <dval> FLOAT_LIT   "constante flotante"

%token INCLUDE "#include"
%token DEFINE  "#define"
%token CONST   "const"
%token INT     "int"
%token DOUBLE  "double"
%token MAIN    "main"
%token RETURN  "return"
%token IF      "if"
%token ELSE    "else"
%token WHILE   "while"
%token EQ      "=="
%token NE      "!="
%token LE      "<="
%token GE      ">="
%token AND     "&&"
%token OR      "||"

%type <tipo>   tipo literal expresion
%type <args>   lista_args lista_args_opt
%type <params> params params_opt

/* Precedencia: de menor a mayor */
%nonassoc LOWER_THAN_ELSE
%nonassoc ELSE
%left  OR
%left  AND
%left  EQ NE
%left  '<' '>' LE GE
%left  '+' '-'
%left  '*' '/'
%right '!' UMINUS

%start programa

%%

/* ================= Programa ================= */

programa
    : /* vacío */
    | programa elemento
    ;

elemento
    : INCLUDE LIBNAME                    { incluir_libreria($2); }
    | DEFINE ID literal                  { definir_macro($2, $3, @2.first_line); }
    | decl_const
    | funcion
    | funcion_main
    | error ';'                          { yyerrok; }
    | error '}'                          { yyerrok; }
    ;

literal
    : INT_LIT                            { $$ = T_INT; }
    | FLOAT_LIT                          { $$ = T_DOUBLE; }
    | STRING_LIT                         { $$ = T_STRING; free($1); }
    ;

tipo
    : INT                                { $$ = T_INT; }
    | DOUBLE                             { $$ = T_DOUBLE; }
    ;

/* ================= Constantes (globales o locales) ================= */

decl_const
    : CONST tipo ID '=' expresion ';'
        { declarar($3, $2, C_CONSTANTE, 1, $5, @3.first_line); }
    ;

/* ================= Funciones ================= */

funcion
    : tipo ID '(' params_opt ')'
        { iniciar_funcion($2, $1, $4, @2.first_line); }
      bloque
        { terminar_funcion(); }
    ;

funcion_main
    : INT MAIN '(' ')'
        {
            Params *p = params_nuevo();
            iniciar_funcion(strdup("main"), T_INT, p, @2.first_line);
        }
      bloque
        { terminar_funcion(); }
    ;

params_opt
    : /* vacío */                        { $$ = params_nuevo(); }
    | params                             { $$ = $1; }
    ;

params
    : tipo ID                            { $$ = params_nuevo(); params_agregar($$, $1, $2, @2.first_line); }
    | params ',' tipo ID                 { $$ = $1; params_agregar($$, $3, $4, @4.first_line); }
    ;

/* ================= Bloques y sentencias ================= */

bloque
    : '{' lista_sent '}'
    ;

lista_sent
    : /* vacío */
    | lista_sent sentencia
    ;

sentencia
    : tipo ID ';'
        { declarar($2, $1, C_VARIABLE, 0, T_ERROR, @2.first_line); }
    | tipo ID '=' expresion ';'
        { declarar($2, $1, C_VARIABLE, 1, $4, @2.first_line); }
    | decl_const
    | ID '=' expresion ';'
        { asignar($1, $3, @1.first_line); }
    | ID '(' lista_args_opt ')' ';'
        { verificar_llamada($1, $3, @1.first_line); }
    | cabecera_if sentencia %prec LOWER_THAN_ELSE
    | cabecera_if sentencia ELSE sentencia
    | cabecera_while sentencia
    | RETURN expresion ';'
        { verificar_retorno($2, @1.first_line); }
    | bloque
    | error ';'                          { yyerrok; }
    ;

/* Cabeceras de las sentencias selectiva e iterativa: validan la condición (7.2) */

cabecera_if
    : IF '(' { cond_ctx = "if"; } expresion
        { cond_ctx = NULL; verificar_condicion($4, "if", @1.first_line); }
      ')'
    ;

cabecera_while
    : WHILE '(' { cond_ctx = "while"; } expresion
        { cond_ctx = NULL; verificar_condicion($4, "while", @1.first_line); }
      ')'
    ;

/* ================= Expresiones ================= */

expresion
    : INT_LIT                            { $$ = T_INT; }
    | FLOAT_LIT                          { $$ = T_DOUBLE; }
    | STRING_LIT                         { $$ = T_STRING; free($1); }
    | ID                                 { $$ = usar_variable($1, @1.first_line); }
    | ID '(' lista_args_opt ')'          { $$ = verificar_llamada($1, $3, @1.first_line); }
    | '(' expresion ')'                  { $$ = $2; }
    | expresion '+' expresion            { $$ = tipo_aritmetico($1, $3, @2.first_line); }
    | expresion '-' expresion            { $$ = tipo_aritmetico($1, $3, @2.first_line); }
    | expresion '*' expresion            { $$ = tipo_aritmetico($1, $3, @2.first_line); }
    | expresion '/' expresion            { $$ = tipo_aritmetico($1, $3, @2.first_line); }
    | expresion '<' expresion            { $$ = tipo_logico($1, $3, @2.first_line); }
    | expresion '>' expresion            { $$ = tipo_logico($1, $3, @2.first_line); }
    | expresion LE expresion             { $$ = tipo_logico($1, $3, @2.first_line); }
    | expresion GE expresion             { $$ = tipo_logico($1, $3, @2.first_line); }
    | expresion EQ expresion             { $$ = tipo_logico($1, $3, @2.first_line); }
    | expresion NE expresion             { $$ = tipo_logico($1, $3, @2.first_line); }
    | expresion AND expresion            { $$ = tipo_logico($1, $3, @2.first_line); }
    | expresion OR expresion             { $$ = tipo_logico($1, $3, @2.first_line); }
    | '!' expresion                      { $$ = tipo_logico($2, $2, @1.first_line); }
    | '-' expresion %prec UMINUS         { $$ = tipo_aritmetico($2, T_INT, @1.first_line); }
    ;

lista_args_opt
    : /* vacío */                        { $$ = args_nuevo(); }
    | lista_args                         { $$ = $1; }
    ;

lista_args
    : expresion                          { $$ = args_nuevo(); args_agregar($$, $1); }
    | lista_args ',' expresion           { $$ = $1; args_agregar($$, $3); }
    ;

%%

/* ------------------------------------------------------------------ */
/*  Reporte de errores sintácticos (mensajes de Bison en español)      */
/* ------------------------------------------------------------------ */
void yyerror(const char *msg) {
    static const char *pares[][2] = {
        { "syntax error, ", ""                   },
        { "syntax error",   "error de sintaxis"  },
        { "unexpected ",    "token inesperado "  },
        { ", expecting ",   ", se esperaba "     },
        { " or ",           " o "                },
        { "end of file",    "fin de archivo"     },
        { "$end",           "fin de archivo"     }
    };
    char salida[512];
    size_t n = 0, i, j;
    const char *p = msg;

    while (*p && n < sizeof salida - 1) {
        int reemplazado = 0;
        for (i = 0; i < sizeof pares / sizeof pares[0]; i++) {
            size_t len = strlen(pares[i][0]);
            if (strncmp(p, pares[i][0], len) == 0) {
                for (j = 0; pares[i][1][j] && n < sizeof salida - 1; j++)
                    salida[n++] = pares[i][1][j];
                p += len;
                reemplazado = 1;
                break;
            }
        }
        if (!reemplazado) salida[n++] = *p++;
    }
    salida[n] = '\0';
    error_sintactico(yylloc.first_line, "%s.", salida);
}

/* ------------------------------------------------------------------ */
/*  Programa principal                                                 */
/* ------------------------------------------------------------------ */
int main(int argc, char **argv) {
    const char *archivo = "(entrada estándar)";
    int fallo;

    if (argc > 1) {
        yyin = fopen(argv[1], "r");
        if (!yyin) {
            perror(argv[1]);
            return 2;
        }
        archivo = argv[1];
    }

    ts_iniciar();
    printf("=== SlimC Analyzer: analizando %s ===\n\n", archivo);

    yyparse();

    ts_imprimir();
    fallo = imprimir_resumen();

    ts_liberar();
    if (yyin && yyin != stdin) fclose(yyin);
    return fallo;
}