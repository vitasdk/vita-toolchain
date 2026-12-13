#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <unistd.h>
#include <sys/stat.h>
#include "vita-import.h"

#define KERNEL_LIBS_STUB "SceKernel"

typedef struct {
	int num;
	struct {
		const char *name;
		const char *postfix;
	} names[1024];
} libs_t;

void usage();
int generate_assembly(vita_imports_t **imports, int imports_count);
int generate_makefile(vita_imports_t **imports, int imports_count);
int generate_cmake(vita_imports_t **imports, int imports_count);

int main(int argc, const char **argv)
{
	int cmake = 0;

	if (argc > 1 && strcmp(argv[1], "-c") == 0) {
		cmake = 1;
		argc--;
		argv++;
	}

	if (argc < 3) {
		usage();
		goto exit_failure;
	}

	int imports_count = argc - 2;

	vita_imports_t **imports = malloc(sizeof(vita_imports_t*) * imports_count);

	int i;
	for (i = 0; i < imports_count; i++)
	{
		vita_imports_t *imp = vita_imports_load(argv[i + 1], 1);

		if (imp == NULL) {
			goto exit_failure;
		}

		imports[i] = imp;
	}

#if defined(_WIN32) && !defined(__CYGWIN__)
	mkdir(argv[argc - 1]);
#else
	mkdir(argv[argc - 1], 0777); // create directory if it doesn't exist
#endif

	if (chdir(argv[argc - 1])) {
		perror(argv[argc - 1]);
		goto exit_failure;
	}

	if (!generate_assembly(imports, imports_count)) {
		fprintf(stderr, "Error generating the assembly file\n");
		goto exit_failure;
	}

	if (cmake) {
		if (!generate_cmake(imports, imports_count)) {
			fprintf(stderr, "Error generating the assembly makefile\n");
			goto exit_failure;
		}
	} else {
		if (!generate_makefile(imports, imports_count)) {
			fprintf(stderr, "Error generating the assembly makefile\n");
			goto exit_failure;
		}
	}

	for (i = 0; i < imports_count; i++)
	{
		vita_imports_free(imports[i]);
	}

	free(imports);

	return EXIT_SUCCESS;
exit_failure:
	return EXIT_FAILURE;
}


int generate_assembly(vita_imports_t **imports, int imports_count)
{
	char filename[128];
	FILE *fp;
	int h, i, j, k;

	for (h = 0; h < imports_count; h++) {
		vita_imports_t *imp = imports[h];

		for (i = 0; i < imp->n_modules; i++) {
			vita_imports_module_t *module = imp->modules[i];
			for (j = 0; j < module->n_libs; j++) {
				vita_imports_lib_t *library = module->libs[j];

				for (k = 0; k < library->n_functions; k++) {
					vita_imports_stub_t *function = library->functions[k];
					const char *fname = function->name;
					char filename[4096];
					snprintf(filename, sizeof(filename), "%s_%s_%s%s.S", module->name, library->name, fname, imp->postfix);
					if ((fp = fopen(filename, "w")) == NULL)
						return 0;
					fprintf(fp, ".arch armv7a\n\n");
					fprintf(fp, ".section .vitalink.fstubs.%s,\"ax\",%%progbits\n\n", library->name);
					fprintf(fp,
						"\t.align 4\n"
						"\t.global %s\n"
						"\t.type %s, %%function\n"
						"%s:\n"
						".if GEN_WEAK_EXPORTS\n"
						"\t.word 0x%04X0008\n"
						".else\n"
						"\t.word 0x%04X0000\n"
						".endif //GEN_WEAK_EXPORTS\n"
						"\t.word 0x%08X\n"
						"\t.word 0x%08X\n"
						"\t.align 4\n\n",
						fname, fname, fname,
						((library->flags >> 16) & 0xFFFF),
						((library->flags >> 16) & 0xFFFF),
						library->NID,
						function->NID);
					fclose(fp);
				}

				for (k = 0; k < library->n_variables; k++) {
					vita_imports_stub_t *variable = library->variables[k];
					const char *vname = variable->name;
					char filename[4096];
					snprintf(filename, sizeof(filename), "%s_%s_%s%s.S", module->name, library->name, vname, imp->postfix);
					if ((fp = fopen(filename, "w")) == NULL)
						return 0;
					fprintf(fp, ".arch armv7a\n\n");
					fprintf(fp, ".section .vitalink.vstubs.%s,\"\",%%progbits\n\n", library->name);
					fprintf(fp,
						"\t.align 4\n"
						"\t.global %s\n"
						"\t.type %s, %%object\n"
						"%s:\n"
						".if GEN_WEAK_EXPORTS\n"
						"\t.word 0x%04X0008\n"
						".else\n"
						"\t.word 0x%04X0000\n"
						".endif //GEN_WEAK_EXPORTS\n"
						"\t.word 0x%08X\n"
						"\t.word 0x%08X\n"
						"\t.align 4\n\n",
						vname, vname, vname,
						((library->flags >> 16) & 0xFFFF),
						((library->flags >> 16) & 0xFFFF),
						library->NID,
						variable->NID);
					fclose(fp);
				}
			}
		}
	}

	return 1;
}

char *g_kernel_objs;
size_t g_special_size, g_special_written;
FILE *fp;

void write_symbol(const char *symbol, int is_kernel)
{
	if (is_kernel) {
		size_t len = strlen(symbol);
		while (g_special_written + len >= g_special_size) {
			g_special_size *= 2;
			g_kernel_objs = realloc(g_kernel_objs, g_special_size);
		}
		strcat(g_kernel_objs, symbol);
		g_special_written += len;
	}
	fprintf(fp, "%s", symbol); // write regardless if its kernel or not
}

void write_cmake_sources(FILE *fp, const char *modname, const char *postfix, vita_imports_lib_t *library)
{
	int k;

	for (k = 0; k < library->n_functions; k++) {
		vita_imports_stub_t *function = library->functions[k];
		fprintf(fp, "\t\"%s_%s_%s%s.S\"\n", modname, library->name, function->name, postfix);
	}
	for (k = 0; k < library->n_variables; k++) {
		vita_imports_stub_t *variable = library->variables[k];
		fprintf(fp, "\t\"%s_%s_%s%s.S\"\n", modname, library->name, variable->name, postfix);
	}
}

int generate_cmake_user(FILE *fp, const char *postfix, vita_imports_module_t *module)
{
	int i;
	int found_libs = 0;

	for (i = 0; i < module->n_libs; i++)
	{
		vita_imports_lib_t *library = module->libs[i];

		// Kernel libraries are emitted as their own strong archives.
		if (library->is_kernel)
			continue;
		if (!library->n_functions && !library->n_variables)
			continue;

		if (!found_libs)
		{
			fprintf(fp, "set(%s%s_USER_ASM\n", module->name, postfix);
			found_libs = 1;
		}

		write_cmake_sources(fp, module->name, postfix, library);
	}

	if (found_libs)
	{
		fputs(")\n\n", fp);
	}

	return found_libs;
}

int generate_cmake_anchor(FILE *fp, const char *postfix, vita_imports_module_t *module)
{
	char filename[4096];
	FILE *anchor;

	// CMake requires a source for otherwise-empty module archives emitted for
	// pure-kernel modules.
	snprintf(filename, sizeof(filename), "%s%s_empty.S", module->name, postfix);
	if ((anchor = fopen(filename, "w")) == NULL)
		return 0;
	fputs(".section .note.GNU-stack,\"\",%progbits\n", anchor);
	fclose(anchor);

	fprintf(fp,
		"set(%s%s_USER_ASM\n"
		"\t\"%s\"\n"
		")\n\n",
		module->name, postfix, filename);

	return 1;
}

int generate_cmake_kernel(FILE *fp, const char *modname, const char *postfix, vita_imports_lib_t *library)
{
	if (!library->n_functions && !library->n_variables)
		return 0;

	fprintf(fp, "set(%s%s_KERNEL_ASM\n", library->name, postfix);
	write_cmake_sources(fp, modname, postfix, library);
	fputs(")\n\n", fp);

	return 1;
}

int generate_cmake(vita_imports_t **imports, int imports_count)
{
	int h, i, j;

	// TODO: something dynamic
	libs_t user_libs = {0};
	libs_t weak_only_libs = {0};
	libs_t kernel_libs = {0};

	if ((fp = fopen("CMakeLists.txt", "w")) == NULL) {
		return 0;
	}

	fputs(
		"cmake_minimum_required(VERSION 3.16)\n\n"
		"if(NOT DEFINED CMAKE_TOOLCHAIN_FILE)\n"
		"\tif(DEFINED ENV{VITASDK})\n"
		"\t\tset(CMAKE_TOOLCHAIN_FILE \"$ENV{VITASDK}/share/vita.toolchain.cmake\" CACHE PATH \"toolchain file\")\n"
		"\telse()\n"
		"\t\tmessage(FATAL_ERROR \"Please define VITASDK to point to your SDK path!\")\n"
		"\tendif()\n"
		"endif()\n"
		"project(vitalibs LANGUAGES ASM)\n\n"
		"set(VITA_STUBS_OUTPUT_DIRECTORY \"${CMAKE_CURRENT_BINARY_DIR}\" CACHE PATH \"Stub archive output directory\")\n"
		"set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY \"${VITA_STUBS_OUTPUT_DIRECTORY}\")\n"
		"foreach(config DEBUG RELEASE RELWITHDEBINFO MINSIZEREL)\n"
		"\tset(CMAKE_ARCHIVE_OUTPUT_DIRECTORY_${config} \"${VITA_STUBS_OUTPUT_DIRECTORY}\")\n"
		"endforeach()\n\n", fp);

	for (h = 0; h < imports_count; ++h)
	{
		vita_imports_t *imp = imports[h];

		for (i = 0; i < imp->n_modules; i++)
		{
			vita_imports_module_t *module = imp->modules[i];
			int has_same_name_kernel = 0;

			// generate user libs first
			if (!generate_cmake_user(fp, imp->postfix, module) &&
				!generate_cmake_anchor(fp, imp->postfix, module)) {
				fclose(fp);
				return 0;
			}

			for (j = 0; j < imp->modules[i]->n_libs; j++)
			{
				vita_imports_lib_t *library = imp->modules[i]->libs[j];

				if (!library->is_kernel)
					continue;

				if (generate_cmake_kernel(fp, module->name, imp->postfix, library))
				{
					kernel_libs.names[kernel_libs.num].name = library->name;
					kernel_libs.names[kernel_libs.num].postfix = imp->postfix;
					kernel_libs.num++;
					if (strcmp(library->name, module->name) == 0)
						has_same_name_kernel = 1;
				}
			}

			if (has_same_name_kernel)
			{
				weak_only_libs.names[weak_only_libs.num].name = module->name;
				weak_only_libs.names[weak_only_libs.num].postfix = imp->postfix;
				weak_only_libs.num++;
			}
			else
			{
				user_libs.names[user_libs.num].name = module->name;
				user_libs.names[user_libs.num].postfix = imp->postfix;
				user_libs.num++;
			}
		}
	}

	if (user_libs.num > 0)
	{
		fputs("set(USER_LIBRARIES\n", fp);

		for (i = 0; i < user_libs.num; ++i)
		{
			fprintf(fp, "\t\"%s%s\"\n", user_libs.names[i].name, user_libs.names[i].postfix);
		}

		fputs(")\n\n", fp);
	}

	if (weak_only_libs.num > 0)
	{
		fputs("set(WEAK_ONLY_LIBRARIES\n", fp);

		for (i = 0; i < weak_only_libs.num; ++i)
		{
			fprintf(fp, "\t\"%s%s\"\n", weak_only_libs.names[i].name, weak_only_libs.names[i].postfix);
		}

		fputs(")\n\n", fp);
	}

	if (kernel_libs.num > 0)
	{
		fputs("set(KERNEL_LIBRARIES\n", fp);

		for (i = 0; i < kernel_libs.num; ++i)
		{
			fprintf(fp, "\t\"%s%s\"\n", kernel_libs.names[i].name, kernel_libs.names[i].postfix);
		}

		fputs(")\n\n", fp);
	}

	if (user_libs.num > 0)
	{
		fputs(
			"foreach(library ${USER_LIBRARIES})\n"
			"\tadd_library(${library}_stub STATIC ${${library}_USER_ASM})\n"
			"\ttarget_compile_definitions(${library}_stub PRIVATE -DGEN_WEAK_EXPORTS=0)\n"
			"\tadd_library(${library}_stub_weak STATIC ${${library}_USER_ASM})\n"
			"\ttarget_compile_definitions(${library}_stub_weak PRIVATE -DGEN_WEAK_EXPORTS=1)\n"
			"endforeach(library)\n\n", fp);
	}

	if (weak_only_libs.num > 0)
	{
		fputs(
			"foreach(library ${WEAK_ONLY_LIBRARIES})\n"
			"\tadd_library(${library}_stub_weak STATIC ${${library}_USER_ASM})\n"
			"\ttarget_compile_definitions(${library}_stub_weak PRIVATE -DGEN_WEAK_EXPORTS=1)\n"
			"endforeach(library)\n\n", fp);
	}

	if (kernel_libs.num > 0)
	{
		fputs(
			"foreach(library ${KERNEL_LIBRARIES})\n"
			"\tadd_library(${library}_stub STATIC ${${library}_KERNEL_ASM})\n"
			"\ttarget_compile_definitions(${library}_stub PRIVATE -DGEN_WEAK_EXPORTS=0)\n"
			"\tinstall(TARGETS ${library}_stub DESTINATION $ENV{VITASDK}/arm-vita-eabi/lib/)\n"
			"endforeach(library)\n\n", fp);
	}

	fclose(fp);
	return 1;
}

int generate_makefile(vita_imports_t **imports, int imports_count)
{
	int h, i, j, k;
	int is_special;

	if ((fp = fopen("Makefile", "w")) == NULL) {
		return 0;
	}

	g_special_size = 1024;
	g_special_written = 0;
	g_kernel_objs = malloc(g_special_size);
	g_kernel_objs[0] = '\0';

	fputs(
		"ifdef VITASDK\n"
		"PREFIX = $(VITASDK)/bin/\n"
		"endif\n\n"
		"ARCH ?= $(PREFIX)arm-vita-eabi\n"
		"AS = $(ARCH)-as\n"
		"AR = $(ARCH)-ar\n"
		"RANLIB = $(ARCH)-ranlib\n\n"
		"TARGETS =", fp);

	for (h = 0; h < imports_count; h++) {
		vita_imports_t *imp = imports[h];

		for (i = 0; i < imp->n_modules; i++) {
			fprintf(fp, " lib%s%s_stub.a", imp->modules[i]->name, imp->postfix);

			for (j = 0; j < imp->modules[i]->n_libs; j++) {
				vita_imports_lib_t *library = imp->modules[i]->libs[j];

				if (!library->is_kernel)
					continue;

				fprintf(fp, " lib%s%s_stub.a", library->name, imp->postfix);
			}
		}
	}

	fprintf(fp, "\nTARGETS_WEAK =");
	for (h = 0; h < imports_count; h++) {
		vita_imports_t *imp = imports[h];

		for (i = 0; i < imp->n_modules; i++) {
			fprintf(fp, " lib%s%s_stub_weak.a", imp->modules[i]->name, imp->postfix);
		}
	}

	fprintf(fp, "\n\n");

	for (h = 0; h < imports_count; h++) {
		vita_imports_t *imp = imports[h];

		for (i = 0; i < imp->n_modules; i++) {
			vita_imports_module_t *module = imp->modules[i];
			is_special = (strcmp(KERNEL_LIBS_STUB, module->name) == 0);

			for (int weak = 0; weak < 2; weak++) {
				if (!is_special) {
					fprintf(fp, "%s%s%s =", module->name, imp->postfix, weak ? "_weak_OBJS" : "_OBJS");
				}

				for (j = 0; j < module->n_libs; j++) {
					vita_imports_lib_t *library = module->libs[j];

					if(library->is_kernel)
						continue;
					if (!library->n_functions && !library->n_variables)
						continue;

					char buf[4096];
					for (k = 0; k < library->n_functions; k++) {
						vita_imports_stub_t *function = library->functions[k];
						snprintf(buf, sizeof(buf), " %s_%s_%s%s.%s", module->name, library->name, function->name, imp->postfix, weak ? "wo" : "o");
						write_symbol(buf, is_special);
					}
					for (k = 0; k < library->n_variables; k++) {
						vita_imports_stub_t *variable = library->variables[k];
						snprintf(buf, sizeof(buf), " %s_%s_%s%s.%s", module->name, library->name, variable->name, imp->postfix, weak ? "wo" : "o");
						write_symbol(buf, is_special);
					}
				}

				if (!is_special) {
					fprintf(fp, "\n");
				}
			}

			for (j = 0; j < module->n_libs; j++) {
				vita_imports_lib_t *library = module->libs[j];

				if (!library->is_kernel)
					continue;
				if (!library->n_functions && !library->n_variables)
					continue;

				char buf[4096];

				fprintf(fp, "%s%s_OBJS =", library->name, imp->postfix);

				for (k = 0; k < library->n_functions; k++) {
					vita_imports_stub_t *function = library->functions[k];
					snprintf(buf, sizeof(buf), " %s_%s_%s%s.o", module->name, library->name, function->name, imp->postfix);
					write_symbol(buf, 1);
				}

				for (k = 0; k < library->n_variables; k++) {
					vita_imports_stub_t *variable = library->variables[k];
					snprintf(buf, sizeof(buf), " %s_%s_%s%s.o", module->name, library->name, variable->name, imp->postfix);
					write_symbol(buf, 1);
				}

				fprintf(fp, "\n");
			}
		}
	}

	// write kernel lib stub
	fprintf(fp, "%s_OBJS =%s\n", KERNEL_LIBS_STUB, g_kernel_objs);

	fputs(
		"ALL_OBJS=\n\n"
		"all: $(TARGETS) $(TARGETS_WEAK)\n\n"
		"define LIBRARY_template\n"
		" $(1): $$($(1:lib%_stub.a=%)_OBJS)\n"
		" ALL_OBJS += $$($(1:lib%_stub.a=%)_OBJS)\n"
		"endef\n"
		"define LIBRARY_WEAK_template\n"
		" $(1): $$($(1:lib%_stub_weak.a=%)_weak_OBJS)\n"
		" ALL_OBJS += $$($(1:lib%_stub_weak.a=%)_weak_OBJS)\n"
		"endef\n\n"
		"$(foreach library,$(TARGETS),$(eval $(call LIBRARY_template,$(library))))\n"
		"$(foreach library,$(TARGETS_WEAK),$(eval $(call LIBRARY_WEAK_template,$(library))))\n\n"
		"install: $(TARGETS) $(TARGETS_WEAK)\n"
		"\tcp $(TARGETS) $(VITASDK)/arm-vita-eabi/lib\n"
		"\tcp $(TARGETS_WEAK) $(VITASDK)/arm-vita-eabi/lib\n\n"
		"clean:\n"
		"\t@$(if $(filter-out 1.% 2.% 3.%,$(MAKE_VERSION)),$(file >clean-objs,$(TARGETS) $(TARGETS_WEAK) $(ALL_OBJS)),echo \"$(TARGETS) $(TARGETS_WEAK) $(ALL_OBJS)\" > clean-objs)\n"
		"\txargs rm -f < clean-objs\n"
		"\trm -f clean-objs\n\n"
		"$(TARGETS) $(TARGETS_WEAK):\n"
		"\t@$(if $(filter-out 1.% 2.% 3.%,$(MAKE_VERSION)),$(file >$@-objs,$?),echo \"$?\" > $@-objs)\n"
		"\t$(AR) cru $@ @$@-objs\n"
		"\t$(RANLIB) $@\n\n"
		"%.o: %.S\n"
		"\t$(AS) --defsym GEN_WEAK_EXPORTS=0 $< -o $@\n\n"
		"%.wo: %.S\n"
		"\t$(AS) --defsym GEN_WEAK_EXPORTS=1 $< -o $@\n"
		, fp);

	fclose(fp);
	free(g_kernel_objs);

	return 1;
}

void usage()
{
	fprintf(stderr,
		"vita-libs-gen by xerpi\n"
		"usage: vita-libs-gen [-c] nids.yml [extra.yml ...] output-dir\n"
		"\t-c: Generate CMakeLists.txt instead of a Makefile\n"
	);
}
