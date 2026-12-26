// One world-space profile on both sides of every survey join. Fade out the
// border sample instead of stretching its small folds to the horizon.
float survey_rim(vec2 p, float outside) {
	float crest = textureLod(variation,p*.00062,1.).r;
	float folds = textureLod(variation,p*.0019,1.).r;
	float stone = textureLod(variation,p*.005,2.).r;
	return 56.+148.*crest+56.*folds+16.*stone+min(outside*.053,84.);
}
